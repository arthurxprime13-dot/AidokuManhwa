"""Rebuild the SE 2x noise-1 graph from the exact NCNN release tensors."""
import hashlib
import io
import json
import sys
import urllib.request
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F

BASE = ("https://raw.githubusercontent.com/nihui/realcugan-ncnn-vulkan/"
        "395302c5c70f1bff604c974e92e0a87e45c9f9ee/models/models-se/up2x-denoise1x.")
SIZE = 256
NAME = "RealCUGAN-SE-2x-noise1.mlpackage"
OFFSET = 0.5 / 255  # Aidoku MultiArrayModel offsets input and truncates output.


def resource(local, extension, digest):
    path = Path("build") / local
    if not path.exists():
        path.write_bytes(urllib.request.urlopen(BASE + extension, timeout=45).read())
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"unexpected {extension} data")
    return data


class Cugan(torch.nn.Module):
    def __init__(self):
        super().__init__()
        graph = resource("ncnn.param", "param", "4b3b5c5710ad1d00503c8243417aa75f13fe497723e8b4952e8b1abfc08f9b84")
        weights = io.BytesIO(resource("weights.bin", "bin", "09373c4fddfd2a57fb4af5e516eba1b4c9caa132fd52ffd01bcaefee543bf7f6"))
        self.layers = []
        for line in graph.decode().splitlines()[2:]:
            kind, name, ni, no, *args = line.split()
            ni, no = int(ni), int(no)
            inputs, outputs = args[:ni], args[ni:ni+no]
            attrs = dict(p.split("=") for p in args[ni+no:])
            if kind in ("Convolution", "Deconvolution", "InnerProduct"):
                dim = int(attrs["0"])
                linear = kind == "InnerProduct"
                count = int(attrs["2" if linear else "6"])
                k = 1 if linear else int(attrs["1"])
                if weights.read(4) != bytes.fromhex("476b3001"):
                    raise ValueError("expected fp16 NCNN weights")
                w = np.frombuffer(weights.read(count*2), "<f2").astype("f4").reshape(dim, -1, k, k)
                b = np.frombuffer(weights.read(dim*4), "<f4").copy()
                if kind == "Deconvolution":
                    w = w.transpose(1, 0, 2, 3).copy()
                self.register_buffer(name + "_w", torch.from_numpy(w))
                self.register_buffer(name + "_b", torch.from_numpy(b))
            self.layers.append((kind, name, inputs, outputs, attrs))
        if weights.read():
            raise ValueError("trailing model tensors")

    def forward(self, image):
        blobs = {"in0": F.pad(image - OFFSET, (18, 18, 18, 18), mode="reflect")}
        for op, name, inputs, outputs, attrs in self.layers[1:]:
            x = blobs[inputs[0]]
            if op in ("Convolution", "InnerProduct", "Deconvolution"):
                conv = F.conv_transpose2d if op == "Deconvolution" else F.conv2d
                x = conv(x, getattr(self, name + "_w"), getattr(self, name + "_b"),
                         stride=int(attrs.get("3", 1)), padding=int(attrs.get("4", 0)))
                act = attrs.get("9")
                if act == "2":
                    x = F.leaky_relu(x, 0.1)
                elif act == "1":
                    x = F.relu(x)
                elif act == "4":
                    x = torch.sigmoid(x)
                else:
                    assert act is None
            elif op == "Pooling":
                x = x.mean((2, 3), keepdim=True)
            elif op == "BinaryOp":
                y = blobs[inputs[1]]
                x = x * y if attrs.get("0") == "2" else x + y
            elif op == "Crop":
                pad = int(attrs["-23309"].split(",")[1])
                x = x[:, :, pad:-pad, pad:-pad]
            elif op != "Split":
                raise ValueError(op)
            for key in outputs:
                blobs[key] = x
        return (blobs["out0"] + OFFSET).clamp(0, 1)


def sample():
    y, x = np.indices((SIZE, SIZE))
    rgb = np.stack([x, y, ((x // 16 + y // 16) % 2) * 196 + 30], axis=0)
    rgb[:, (x + 3*y) % 123 < 3] = 8
    return rgb.astype("float32")[None] / 255 + OFFSET


def main():
    Path("build").mkdir(exist_ok=True)
    torch.set_num_threads(3)
    net = Cugan().eval()
    arr = sample()
    inp = torch.from_numpy(arr)
    expected = net(inp).numpy()
    assert expected.shape == (1, 3, SIZE*2, SIZE*2)
    if "--reference" in sys.argv:
        from PIL import Image
        for label, data in (("input", arr), ("expected", expected)):
            Image.fromarray((data[0].transpose(1, 2, 0)*255).clip(0, 255).astype("uint8")).save(f"build/{label}.png")
        return
    import coremltools as ct
    model = ct.convert(
        torch.jit.trace(net, inp), convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS16,
        inputs=[ct.TensorType(name="input", shape=inp.shape, dtype=np.float32)],
        outputs=[ct.TensorType(name="output", dtype=np.float32)],
        compute_precision=ct.precision.FLOAT16,
    )
    model.author = "bilibili / Real-CUGAN"
    model.license = Path("RealCUGAN/LICENSE").read_text()
    model.short_description = "SE 2x, denoise 1. RGB tiles for Aidoku."
    folder = Path("build/Models")
    folder.mkdir(exist_ok=True)
    dest = folder / NAME
    model.save(str(dest))
    metadata = {
        "name": "Real-CUGAN SE (2x, denoise 1)", "file": NAME, "type": "multiarray",
        "miniOS": 16, "version": 1, "tags": ["2x", "manhwa"],
        "info": "Real-CUGAN by bilibili. Use Best Quality for blended tile edges.",
        "config": {
            "blockSize": SIZE, "scale": 2, "tileOverlap": 40, "shrinkSize": 0,
            "inputName": "input", "outputName": "output", "preserveGrayscale": True,
        },
    }
    (folder / (NAME + ".json")).write_text(json.dumps(metadata, indent=2) + "\n")
    for units in (ct.ComputeUnit.CPU_ONLY, ct.ComputeUnit.ALL):
        saved = ct.models.MLModel(str(dest), compute_units=units)
        output = saved.predict({"input": arr})["output"]
        assert output.dtype == np.float32 and output.shape == expected.shape
        error = np.abs(expected - output) * 255
        print(units, "mean and 99th percentile absolute error", error.mean(), np.percentile(error, 99))
        assert np.isfinite(output).all() and error.mean() < 1 and np.percentile(error, 99) < 5


if __name__ == "__main__":
    main()
