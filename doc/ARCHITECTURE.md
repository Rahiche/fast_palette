# Architecture and trade-offs

## From encoded bytes to a palette

The native paths start with the encoded bytes. The async Flutter API runs native palette work off the UI isolate. For a `MemoryImage`, `FileImage` or bundled asset it can obtain the original bytes without a GPU round trip. If a decoded thumbnail is already cached, using that thumbnail can be faster, especially on large PNGs. See the [complete theme comparison](BENCHMARKS.md).

### JPEG

For large images, the decoder works with one average per 8×8 block. It reconstructs RGB from quantized DC coefficients and skips AC detail. Chroma subsampling and rounding can make the result differ from a scaled reference decode. A small bright detail may disappear into its surrounding block.

* Eligible baseline JPEGs can use four threads including the caller. Each worker builds a local histogram and tracks distinct colors. The merge preserves separate colors even if they land in the same 4-bit bin. Workers sleep on condition variables while the caller stitches slices or the pool is idle. Small scans, low-core machines, grayscale images and scans with restart markers use the sequential path.
* On an interleaved progressive DC scan with all components and at most one bit left to read, the default may stop after that scan. Set `refineProgressiveDc` to read the available remaining DC bits. This uses an intermediate DC grid and still omits AC detail.
* Small baseline images use full inverse DCT. For fine detail in a larger image see [JPEG quality options](USAGE.md#jpeg-quality-options). The asynchronous Flutter fallback uses original dimensions when the caller requests full JPEG decoding.

### PNG, GIF and BMP

PNG inflation and filtering run on the entire stream. The decoder retains adjacent scanlines for the filters. For non-interlaced truecolor images above 262,144 pixels the histogram normally samples one pixel per 2×2 tile, or one per 4×4 tile above 2.2 megapixels. Sample positions rotate across rows and columns to reduce aliasing. Incomplete edge tiles can contribute fewer samples. Indexed images use palette counters. The `densePng` option includes every eligible pixel through 16 megapixels. Very large images still use sampling to bound histogram sums.

GIF uses first-frame LZW index counts. The BMP decoder supports uncompressed 8-, 24- and 32-bit data and selected bitfield masks. For other supported formats the asynchronous API can fall back to the platform image codec.

## Quantization

The default native mode retains the API name `PaletteMode.oklabPca`. It uses DIN99d coordinates by default, with Oklab available through `PaletteOptions.colorSpace`. The 4,096 histogram bins each store a count and three channel sums, for 64 KiB of bin storage. The decoder also tracks exact colors up to the requested limit and maintains grayscale counts. An exact result describes the pixels sampled, so it can still differ from a full-resolution palette.

The general path partitions occupied bins by principal component and refines the centers with Jancey iterations. The alternative `PaletteMode.wuJancey` uses a 5-bit Wu histogram. Theme creation adds seed selection and `ColorScheme.fromSeed`. Flutter's built-in image provider pipeline uses Celebi quantization and may select a different primary color.

## Video

The native ambient lighting path samples decoded NV12 planes directly. Its timing covers processing the resident frame. Video decoding, frame transport, display and LED output have separate costs. The browser preview samples RGBA in JavaScript.

## Platform support

Dart 3.10 and Flutter 3.38 or later use [the build hook](../hook/build.dart) to compile the C99 library. Windows and builds without pthreads use sequential JPEG decoding. Web uses the Dart fallback with Flutter image decoding. See the [native API](../src/fast_palette.h) for buffer layouts, flags and the NV12 interface.

## Academic References

* **Accelerated Jancey K-Means:** Bounds, Celebi, & Maxwell, *Journal of Electronic Imaging* (Oct 2024).
* **Hamerly's Triangle-Inequality K-Means:** G. Hamerly, *SIAM International Conference on Data Mining* (2010).
* **CIEDE2000 Color Difference:** Sharma, Wu, & Dalal, *Color Research & Application* (2005).
* **Wu's Color Quantizer:** X. Wu, *Graphics Gems II* (1991).
* **Oklab Perceptual Color Space:** B. Ottosson (2020).
