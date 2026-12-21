# 07. Arrays, Matrices, and Spans

DelSafe provides fixed-size 1D and multidimensional arrays (matrices), growable dynamic arrays, and zero-copy `Span<T>` / `ReadOnlySpan<T>` views.

---

## 1. Fixed-Size Arrays & Multidimensional Matrices

All array indexing in DelSafe is **0-based**.

- 1D fixed array: `array[5] of Int32` (indices `0..4`).
- 2D matrix: `array[3, 3] of Int32` (indexed as `m[row, col]`).
- 3D / 4D arrays: `array[2, 2, 2] of Int32`, `array[2, 2, 2, 2] of Int32`.
- Zero-initialize any fixed array with `Default(array[N] of T)`.

## 2. Dynamic Arrays (`array of T`)

- Declared as `array of T`.
- Initialized from array literals (`[1, 2, 3]`).
- Common operations: `arr.Push(val)`, `Length(borrow arr)`, `SetLength(arr, n)`, `arr[i]`, and `for x in arr do`.

## 3. Zero-Copy Views: `Span<T>` & `ReadOnlySpan<T>`

- `Span<T>` is a mutable borrowed view (`ptr` + `len`) over contiguous elements.
- `ReadOnlySpan<T>` is an immutable borrowed view; `Span<T>` widens zero-copy to `ReadOnlySpan<T>`.
- Create views via `arr.AsSpan()`, `SpanFromArray(arr)`, `arr.AsReadOnlySpan()`, `AsReadOnlySpan(borrow arr)`, `str.AsBytes()`, or `SubSpan(view, offset, count)`.
- Query length via `view.len` or `Length(view)`.
- Escape checks prevent returning or storing a `Span<T>` that outlives its backing buffer (`E0310`).

## 4. UFCS Functional Helpers (`import Collections;`)

`std/collections.dels` provides zero-boilerplate functional helpers callable via UFCS:

- On dynamic arrays: `Filter<T>`, `Map<T, U>`, `Fold<T, Acc>`, `Any<T>`, `All<T>`, `Find<T>`
- On `ReadOnlySpan<T>`: `FilterSpan<T>`, `FoldSpan<T, Acc>`, `AnySpan<T>`, `AllSpan<T>`, `FindSpan<T>`
- Algorithms: `Sort<T>`, `BinarySearch<T>`, `Reverse<T>`

---

## 5. Complete Example

```delsafe
module arrays_and_spans_demo;

import Collections;

type
    Vec4 = array[4] of Int32;
    Mat3 = array[3, 3] of Int32;

function SumView(ro: ReadOnlySpan<Int32>) return Int32 is
var
    total: Int32;
begin
    total := 0;
    for v in ro do
        total += v;
    end for;
    return total;
end SumView;

function IsEven(x: Int32) return Bool is
begin
    return (x mod 2) = 0;
end IsEven;

function DoubleIt(x: Int32) return Int32 is
begin
    return x * 2;
end DoubleIt;

program Main;
var
    vec: Vec4;
    mat: Mat3;
    dyn: array of Int32;
    view: ReadOnlySpan<Int32>;
    sub: ReadOnlySpan<Int32>;
    doubled: array of Int32;
begin
    // Fixed 1D array
    vec := Default(Vec4);
    vec[0] := 10;
    vec[3] := 40;
    Assert((vec[0] = 10) and (vec[1] = 0) and (vec[3] = 40));

    // 2D matrix
    mat[0, 0] := 1;
    mat[1, 1] := 5;
    mat[2, 2] := 9;
    Assert(mat[0, 0] + mat[1, 1] + mat[2, 2] = 15);

    // Dynamic array + Push + SetLength + Length
    dyn := [1, 2, 3, 4];
    dyn.Push(5);
    Assert(Length(borrow dyn) = 5);

    var grown: array of Int32;
    SetLength(grown, 3);
    grown[0] := 7;
    Assert(Length(borrow grown) = 3);

    // Mutable Span<T> in-place update
    var mutSp := dyn.AsSpan();
    mutSp[0] := 10;
    Assert(dyn[0] = 10);
    mutSp[0] := 1;

    // Zero-copy ReadOnlySpan + SubSpan + String.AsBytes
    view := dyn.AsReadOnlySpan();
    sub := SubSpan(view, 1, 3);
    Assert((sub.len = 3) and (SumView(sub) = 9));

    let tag := "DEL";
    let tagBytes := tag.AsBytes();
    Assert((tagBytes.len = 3) and (tagBytes[0] = 68));

    // Sort + BinarySearch
    var unsorted: array of Int32 := [40, 10, 30, 20];
    Sort<Int32>(mut borrow unsorted);
    Assert((unsorted[0] = 10) and (unsorted[3] = 40));
    let idxOpt := BinarySearch<Int32>(borrow unsorted, 30);
    Assert(idxOpt.is_some and (idxOpt.value = 2));

    // UFCS Filter / Map pipeline
    doubled := dyn.Filter<Int32>(IsEven).Map<Int32, Int32>(DoubleIt);
    Assert((Length(borrow doubled) = 2) and (doubled[0] = 4) and (doubled[1] = 8));

    PrintLn("Arrays, matrices, and spans demo passed.");
end arrays_and_spans_demo.
```
