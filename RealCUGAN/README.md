# Real-CUGAN SE 2× · denoise 1

The converter uses the FP16 weights in [nihui's NCNN port](https://github.com/nihui/realcugan-ncnn-vulkan/tree/395302c5c70f1bff604c974e92e0a87e45c9f9ee/models/models-se) of [bilibili's Real-CUGAN](https://github.com/bilibili/ailab/tree/main/Real-CUGAN). The binary matches the Windows 20220728 release. See LICENSE for the model attribution.

The conversion workflow builds an iOS 16+ ML Program and checks the saved package with a synthetic color and line pattern against PyTorch. No reader pages are used by CI. For a local comparison, install PyTorch, NumPy and Pillow and run `python RealCUGAN/convert.py --reference` from the repository root. Compare build/expected.png with the output of realcugan-ncnn-vulkan on build/input.png using models-se, -n 1, -s 2 and -t 256.

Extract RealCUGAN-Aidoku.zip in Files. Put both the .mlpackage and its .mlpackage.json directly under On My iPhone → Aidoku → Models. Leave the contents of the .mlpackage together. Reopen the model picker, choose Real-CUGAN SE, turn off downsampling and enable upscaling with Best Quality.

The wrapper expects planar RGB floats in Aidoku's range. It uses 18 pixels of reflection padding and compensates for Aidoku's half-step input bias and output truncation. Each 256×256 tile produces 512×512 pixels. Best Quality blends a 40-pixel overlap. Unlike NCNN's cross-tile synchronization, each Core ML call computes local channel statistics, so details can differ.
