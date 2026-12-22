# 15. Concurrency

DelSafe provides OS-thread concurrency with `async function`, `spawn`, `await`, `Task<T>`, typed channels (`Channel<T>`), and synchronization primitives in `std/sync.dels` (`import Sync;`), guarded at compile time by `Send` / `Sync` checks (**`E0965`**).

---

## 1. Tasks (`async`, `spawn`, `await`, `Task<T>`)

- **`async function Name(...) return T`** declares a coroutine/task returning `Task<T>`.
- **`spawn Call(...)`** starts a routine concurrently and returns a `Task<T>` handle (`@must_use`: ignoring it triggers `E0966`).
- **`await task`** waits for completion and yields the resolved `T` value.
- **`yield;`** cooperatively yields execution inside a task loop.

---

## 2. Channels (`Channel<T>`)

Pass messages safely between threads without shared mutable state:
- `NewChannel<T>(capacity)` — creates a bounded channel.
- `Send(ch, val)` — sends a value into the channel.
- `Recv(ch)` — receives the next value as `Option<T>` (`None` once closed and drained).
- `CloseChannel(ch)` — signals no more values will be sent.

---

## 3. Atomics & Mutexes (`import Sync;`)

- **`AtomicInt32`** — lock-free integer counter created with `NewAtomic(initial)`, updated with `AtomicFetchAdd(borrow a, delta)`, read with `AtomicLoad(borrow a)`, and freed with `AtomicDestroy(mut borrow a)`.
- **`Mutex`** — created with `NewMutex()`, protects shared mutable data via `MutexLock(borrow mtx)` and `MutexUnlock(borrow mtx)`, freed with `MutexDestroy(mut borrow mtx)`.

---

## 4. Compile-Time Thread Safety (`E0965`)

Values crossing a `spawn` boundary must be `Send`/`Sync`-safe. If you accidentally pass an unsynchronized mutable reference or non-sendable record into `spawn`, compilation fails with **`E0965`**.

---

## 5. Complete Example

```delsafe
module concurrency_demo;

import Sync;

async function SquareAsync(n: Int32) return Int32 is
begin
    yield;
    return n * n;
end SquareAsync;

function ProduceInts(ch: Channel<Int32>; startVal, count: Int32) return Int32 is
begin
    for i := 0 to count - 1 do
        Send(ch, startVal + i);
    end for;
    CloseChannel(ch);
    return count;
end ProduceInts;

function ConsumeSum(ch: Channel<Int32>; count: Int32) return Int32 is
var
    total: Int32;
    got: Option<Int32>;
begin
    total := 0;
    for i := 1 to count do
        got := Recv(ch);
        if got.is_some then
            total += got.value;
        end if;
    end for;
    return total;
end ConsumeSum;

function BumpAtomic(a: AtomicInt32; times: Int32) return Int32 is
begin
    for i := 1 to times do
        _ := AtomicFetchAdd(borrow a, 1);
    end for;
    return times;
end BumpAtomic;

program Main;
var
    tSq: Task<Int32>;
    ch: Channel<Int32>;
    tProd, tCons, tAtom: Task<Int32>;
    atom: AtomicInt32;
begin
    // Spawn and await an async function
    tSq := spawn SquareAsync(7);
    Assert((await tSq) = 49);

    // Channel producer / consumer
    ch := NewChannel<Int32>(4);
    tProd := spawn ProduceInts(ch, 1, 4);
    tCons := spawn ConsumeSum(ch, 4);
    Assert((await tProd) = 4);
    Assert((await tCons) = 10);

    // Atomic counter shared across spawn
    atom := NewAtomic(0);
    tAtom := spawn BumpAtomic(atom, 5);
    Assert((await tAtom) = 5);
    Assert(AtomicLoad(borrow atom) = 5);
    AtomicDestroy(mut borrow atom);

    PrintLn("Concurrency demo passed.");
end concurrency_demo.
```

---

## See Also

- [Concurrency & Low-Level Architecture](../technical/CONCURRENCY_AND_LOW_LEVEL.md)
- [Chapter 09: Async/Await & Concurrency](../course/09_ASYNC_AWAIT_AND_CONCURRENCY.md)
- [11. Pointers and Unsafe](11_POINTERS_AND_UNSAFE.md)
