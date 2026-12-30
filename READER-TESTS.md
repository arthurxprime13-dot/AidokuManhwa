# Trying Real-CUGAN in Aidoku

## Existing installation

1. Transfer RealCUGAN-Aidoku.zip with LocalSend. Extract it in Files.
2. Open the extracted Models folder. Copy **both** RealCUGAN-SE-2x-noise1.mlpackage and RealCUGAN-SE-2x-noise1.mlpackage.json directly into On My iPhone → Aidoku → Models. Keep the package together. Create the Models directory if needed. Avoid a nested Models/Models folder.
3. In Settings → Reader turn Downsample Images off and Upscale Images on. Under Upscaling Models select Real-CUGAN SE (2x, denoise 1). Use Best Quality and set Maximum Image Height to 4000.
4. Open a chapter directly from the source. In the scrolling reader, long-press the image and tap Reload. Compare the same panel at the same zoom with Upscale Images off, reloading again. The original app skips source images at or above the selected height. Individual image height matters, even in a continuous chapter.

## Custom build

Back up your library and local files first. Keep the existing installation when testing. To install separately in Feather, sign the custom build with a distinct bundle identifier and use Semi Local. A separate copy has its own library and needs its sources added. The model is bundled and requires no ZIP. Select it and enable upscaling as above.

Real-CUGAN • Long Strips defaults on for this model. In the Webtoon or continuous scrolling reader, it shows the source image first, then overlays the upscaled sections at the current position and prepares adjacent sections. The original download, Share and Save to Photos stay unchanged. Best Quality blends overlapping tiles. Switch Long Strips off to use the regular height-limited processor. Paged mode keeps its usual height limit.

The overlay is intended for upright still images up to 2048 px wide. Animated GIFs, rotated pages and wider inputs retain the source image in strip mode. The source still needs to decode in memory. Heavy zoom, fast scrolling or memory pressure may briefly show original detail. Use Reload after a memory warning if needed.

## Checks

- The reference graph uses the same weights as the Windows SE 2x noise-1 sample. On a synthetic RGB pattern the mean absolute difference from NCNN was 0.124 out of 255.
- On macOS the Core ML conversion test measured 0.334 out of 255 mean absolute difference from the PyTorch reference with CPU-only and default compute units.
- The Swift harness uses the app's model manager and multi-array processor. It loaded the model from both Documents and the bundle. All three Best Quality sections of a 267 × 1479 synthetic image matched the whole-image output exactly.
- The geometry test covers Fast and Best Quality for heights 1 through 4097 and selected larger heights through 100000. This checks row coverage, not device memory.

## iPhone results

- 2026-12-30 — Gallery v11 (ba78e91a), confirmed by the owner: ExHentai opens in the Thumbnail view with whole titles in two columns, covers start soft and turn sharp, the button at the top switches between Thumbnail and Extended, and quick scrolling stays smooth.

- 2026-12-30 — After Gallery v10 (80e1d06a) the owner reported that E-Hentai and ExHentai covers look low quality, and asked for two list views: Thumbnail as the default, and Extended, which is the v10 list. Nothing else from v10 was reported.

- 2026-12-24 — Gallery v8 (0cb8da8a), from the owner's activity log and recording: thumbnails loaded (20, 4 and 11 shown, 0 failed), swiping through pages worked in the paged reader, and frames stayed near 60 a second. The open gallery menu faded out and in about twice a second without a touch. The owner also reported that Watched differs from the website and that reader images must be originals. Tapping a thumbnail to open its page and Add to Favorites were not shown.

- 2026-12-24 — Gallery v7 (2e4e120d): the owner reported a laggy page with dropped frames and glass buttons that darken and glow. In their recording the gallery page moved at about 5 to 10 pictures a second while scrolling. Previews loaded and were cropped correctly for the first set. Opening pages, website favorites and the reader were not shown.

- 2026-12-21 — The owner reported that Method 1 worked well with Real-CUGAN SE 2× denoise 1 in the existing Aidoku installation.
- The custom IPA and Long Strips mode remain untested on the phone. Scrolling, zooming and battery use have no separate device results yet.
