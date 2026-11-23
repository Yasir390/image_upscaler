"""
Builds the ONNX model files the app downloads.

Every output model:
  * takes float32 NCHW input and returns float32 output (what the app sends),
  * computes in float32 (works on every Android CPU, no fp16 kernels needed),
  * stores its weights as float16 (half the download size) and casts them to
    float32 once when ONNX Runtime loads the model.

The four upscalers also get a "_fp16" variant that computes in float16. Phones with
ARMv8.2 half-precision math (most from 2018 on) download those instead: measured
~1.5x faster on a Helio G85. The app picks the variant automatically.

Sources (all open-source, license OK for a free app):
  Real-ESRGAN x4plus / x2plus / anime_6B / general-x4v3  BSD-3   github.com/xinntao/Real-ESRGAN
  GFPGAN v1.4 (ONNX export by FaceFusion)                 Apache-2.0  github.com/TencentARC/GFPGAN
  DDColor tiny (ONNX export by edgetools)                 Apache-2.0  github.com/piddnad/DDColor

Usage:
  python -m venv venv && venv\\Scripts\\pip install torch --index-url https://download.pytorch.org/whl/cpu
  venv\\Scripts\\pip install onnx onnxruntime onnxscript onnxconverter-common numpy
  venv\\Scripts\\python tools\\prepare_models.py

Output goes to build_models/. Upload it to the Hugging Face repo the app downloads
from (kModelBaseUrl in lib/core/models.dart; see README.md).
"""
import argparse
import hashlib
import json
import os
import urllib.request

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

RELEASES = "https://github.com/xinntao/Real-ESRGAN/releases/download"
SOURCES = {
    "RealESRGAN_x4plus.pth": f"{RELEASES}/v0.1.0/RealESRGAN_x4plus.pth",
    "RealESRGAN_x2plus.pth": f"{RELEASES}/v0.2.1/RealESRGAN_x2plus.pth",
    "RealESRGAN_x4plus_anime_6B.pth": f"{RELEASES}/v0.2.2.4/RealESRGAN_x4plus_anime_6B.pth",
    "realesr-general-x4v3.pth": f"{RELEASES}/v0.2.5.0/realesr-general-x4v3.pth",
    "gfpgan_1.4.onnx": "https://github.com/facefusion/facefusion-assets/releases/download/models-3.0.0/gfpgan_1.4.onnx",
    "ddcolor-tiny-fp16.onnx": "https://huggingface.co/edgetools/ddcolor/resolve/main/ddcolor-tiny-fp16.onnx",
}


def fetch(name, cache):
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, name)
    if not os.path.exists(path):
        print(f"  downloading {name} ...")
        urllib.request.urlretrieve(SOURCES[name], path + ".part")
        os.replace(path + ".part", path)
    return path


# --------------------------------------------------------------------------- #
# Real-ESRGAN architectures (copied from BasicSR, BSD-3) for ONNX export.
# --------------------------------------------------------------------------- #
def build_torch_models():
    import torch
    from torch import nn
    from torch.nn import functional as F

    def pixel_unshuffle(x, scale):
        b, c, hh, hw = x.size()
        h, w = hh // scale, hw // scale
        x = x.view(b, c, h, scale, w, scale)
        return x.permute(0, 1, 3, 5, 2, 4).reshape(b, c * scale * scale, h, w)

    class ResidualDenseBlock(nn.Module):
        def __init__(self, nf=64, gc=32):
            super().__init__()
            self.conv1 = nn.Conv2d(nf, gc, 3, 1, 1)
            self.conv2 = nn.Conv2d(nf + gc, gc, 3, 1, 1)
            self.conv3 = nn.Conv2d(nf + 2 * gc, gc, 3, 1, 1)
            self.conv4 = nn.Conv2d(nf + 3 * gc, gc, 3, 1, 1)
            self.conv5 = nn.Conv2d(nf + 4 * gc, nf, 3, 1, 1)
            self.lrelu = nn.LeakyReLU(0.2, True)

        def forward(self, x):
            x1 = self.lrelu(self.conv1(x))
            x2 = self.lrelu(self.conv2(torch.cat((x, x1), 1)))
            x3 = self.lrelu(self.conv3(torch.cat((x, x1, x2), 1)))
            x4 = self.lrelu(self.conv4(torch.cat((x, x1, x2, x3), 1)))
            x5 = self.conv5(torch.cat((x, x1, x2, x3, x4), 1))
            return x5 * 0.2 + x

    class RRDB(nn.Module):
        def __init__(self, nf, gc=32):
            super().__init__()
            self.rdb1 = ResidualDenseBlock(nf, gc)
            self.rdb2 = ResidualDenseBlock(nf, gc)
            self.rdb3 = ResidualDenseBlock(nf, gc)

        def forward(self, x):
            return self.rdb3(self.rdb2(self.rdb1(x))) * 0.2 + x

    class RRDBNet(nn.Module):
        def __init__(self, scale=4, num_block=23, nf=64, gc=32):
            super().__init__()
            self.scale = scale
            in_ch = 3 * (4 if scale == 2 else 16 if scale == 1 else 1)
            self.conv_first = nn.Conv2d(in_ch, nf, 3, 1, 1)
            self.body = nn.Sequential(*[RRDB(nf, gc) for _ in range(num_block)])
            self.conv_body = nn.Conv2d(nf, nf, 3, 1, 1)
            self.conv_up1 = nn.Conv2d(nf, nf, 3, 1, 1)
            self.conv_up2 = nn.Conv2d(nf, nf, 3, 1, 1)
            self.conv_hr = nn.Conv2d(nf, nf, 3, 1, 1)
            self.conv_last = nn.Conv2d(nf, 3, 3, 1, 1)
            self.lrelu = nn.LeakyReLU(0.2, True)

        def forward(self, x):
            if self.scale == 2:
                feat = pixel_unshuffle(x, 2)
            elif self.scale == 1:
                feat = pixel_unshuffle(x, 4)
            else:
                feat = x
            feat = self.conv_first(feat)
            feat = feat + self.conv_body(self.body(feat))
            feat = self.lrelu(self.conv_up1(F.interpolate(feat, scale_factor=2, mode="nearest")))
            feat = self.lrelu(self.conv_up2(F.interpolate(feat, scale_factor=2, mode="nearest")))
            return self.conv_last(self.lrelu(self.conv_hr(feat)))

    class SRVGGNetCompact(nn.Module):
        def __init__(self, nf=64, num_conv=32, upscale=4):
            super().__init__()
            self.upscale = upscale
            body = [nn.Conv2d(3, nf, 3, 1, 1), nn.PReLU(num_parameters=nf)]
            for _ in range(num_conv):
                body += [nn.Conv2d(nf, nf, 3, 1, 1), nn.PReLU(num_parameters=nf)]
            body.append(nn.Conv2d(nf, 3 * upscale * upscale, 3, 1, 1))
            self.body = nn.ModuleList(body)
            self.upsampler = nn.PixelShuffle(upscale)

        def forward(self, x):
            out = x
            for layer in self.body:
                out = layer(out)
            out = self.upsampler(out)
            return out + F.interpolate(x, scale_factor=self.upscale, mode="nearest")

    return torch, RRDBNet, SRVGGNetCompact


def export_esrgan(pth, onnx_path, kind):
    torch, RRDBNet, SRVGGNetCompact = build_torch_models()
    if kind == "x4plus":
        net = RRDBNet(scale=4, num_block=23)
    elif kind == "x2plus":
        net = RRDBNet(scale=2, num_block=23)
    elif kind == "anime6b":
        net = RRDBNet(scale=4, num_block=6)
    elif kind == "general_v3":
        net = SRVGGNetCompact(nf=64, num_conv=32, upscale=4)
    else:
        raise ValueError(kind)
    state = torch.load(pth, map_location="cpu", weights_only=True)
    state = state.get("params_ema", state.get("params", state))
    net.load_state_dict(state, strict=True)
    net.eval()
    dummy = torch.rand(1, 3, 64, 64)
    axes = {"input": {2: "height", 3: "width"}, "output": {2: "out_height", 3: "out_width"}}
    with torch.no_grad():
        try:
            torch.onnx.export(net, dummy, onnx_path, opset_version=17, input_names=["input"],
                              output_names=["output"], dynamic_axes=axes, dynamo=False)
        except TypeError:
            torch.onnx.export(net, dummy, onnx_path, opset_version=17, input_names=["input"],
                              output_names=["output"], dynamic_axes=axes)
    return net


# --------------------------------------------------------------------------- #
# Graph rewriting: fp32 compute, fp16 storage.
# --------------------------------------------------------------------------- #
F16, F32 = TensorProto.FLOAT16, TensorProto.FLOAT


def promote_fp16_to_fp32(model):
    """Turns a graph that computes in fp16 into one that computes in fp32."""
    g = model.graph
    for init in g.initializer:
        if init.data_type == F16:
            arr = numpy_helper.to_array(init).astype(np.float32)
            init.CopyFrom(numpy_helper.from_array(arr, init.name))
    for node in g.node:
        for attr in node.attribute:
            if attr.name == "to" and attr.i == F16:
                attr.i = F32
            if attr.type == onnx.AttributeProto.TENSOR and attr.t.data_type == F16:
                arr = numpy_helper.to_array(attr.t).astype(np.float32)
                attr.t.CopyFrom(numpy_helper.from_array(arr, attr.t.name))
    for vi in list(g.value_info) + list(g.input) + list(g.output):
        if vi.type.tensor_type.elem_type == F16:
            vi.type.tensor_type.elem_type = F32
    return model


def store_weights_fp16(model, min_elements=256):
    """Stores large fp32 weights as fp16 + a Cast node (folded away at load time)."""
    g = model.graph
    graph_inputs = {i.name for i in g.input}
    casts, keep = [], []
    for init in g.initializer:
        if init.data_type == F32 and np.prod(init.dims) >= min_elements and init.name not in graph_inputs:
            arr = numpy_helper.to_array(init)
            half = numpy_helper.from_array(arr.astype(np.float16), init.name + "__fp16")
            keep.append(half)
            casts.append(helper.make_node("Cast", [half.name], [init.name], to=F32, name=init.name + "__cast"))
        else:
            keep.append(init)
    del g.initializer[:]
    g.initializer.extend(keep)
    nodes = casts + list(g.node)
    del g.node[:]
    g.node.extend(nodes)
    return model


def finalize(src_model, out_path):
    m = store_weights_fp16(src_model)
    onnx.checker.check_model(m)
    onnx.save(m, out_path)


# --------------------------------------------------------------------------- #
# Verification with ONNX Runtime.
# --------------------------------------------------------------------------- #
def run(path, x):
    import onnxruntime as ort
    s = ort.InferenceSession(path, providers=["CPUExecutionProvider"])
    return s.run(None, {s.get_inputs()[0].name: x})[0]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="build_models")
    ap.add_argument("--cache", default="build_models/_sources")
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    rng = np.random.default_rng(0)
    manifest = {}

    esrgan = [
        ("realesrgan_x4plus.onnx", "RealESRGAN_x4plus.pth", "x4plus"),
        ("realesrgan_x2plus.onnx", "RealESRGAN_x2plus.pth", "x2plus"),
        ("realesrgan_x4plus_anime_6b.onnx", "RealESRGAN_x4plus_anime_6B.pth", "anime6b"),
        ("realesr_general_x4v3.onnx", "realesr-general-x4v3.pth", "general_v3"),
    ]
    for out_name, pth_name, kind in esrgan:
        print(f"[{out_name}]")
        pth = fetch(pth_name, args.cache)
        ref = os.path.join(args.cache, out_name.replace(".onnx", "_fp32.onnx"))
        export_esrgan(pth, ref, kind)
        out = os.path.join(args.out, out_name)
        finalize(onnx.load(ref), out)
        x = rng.random((1, 3, 96, 96), dtype=np.float32)
        a, b = run(ref, x), run(out, x)
        print(f"  output {b.shape}, max diff vs fp32 = {np.abs(a - b).max():.4f}")

        # fp16-compute variant for phones with ARMv8.2 FP16 (float32 input/output kept).
        from onnxconverter_common import float16
        out16 = os.path.join(args.out, out_name.replace(".onnx", "_fp16.onnx"))
        onnx.save(float16.convert_float_to_float16(onnx.load(ref), keep_io_types=True), out16)
        print(f"  fp16 variant: {os.path.basename(out16)}")

    print("[gfpgan_v1.4.onnx]")
    src = fetch("gfpgan_1.4.onnx", args.cache)
    out = os.path.join(args.out, "gfpgan_v1.4.onnx")
    finalize(onnx.load(src), out)
    x = rng.uniform(-1, 1, (1, 3, 512, 512)).astype(np.float32)
    a, b = run(src, x), run(out, x)
    print(f"  output {b.shape}, max diff vs fp32 = {np.abs(a - b).max():.4f}")

    print("[ddcolor_tiny.onnx]")
    src = fetch("ddcolor-tiny-fp16.onnx", args.cache)
    out = os.path.join(args.out, "ddcolor_tiny.onnx")
    finalize(promote_fp16_to_fp32(onnx.load(src)), out)
    x = rng.random((1, 3, 512, 512), dtype=np.float32)
    b = run(out, x)
    try:
        a = run(src, x)
        print(f"  output {b.shape}, max diff vs original = {np.abs(a - b).max():.4f}")
    except Exception as e:  # the fp16 original may not run on desktop CPU
        print(f"  output {b.shape} (original fp16 model not runnable here: {type(e).__name__})")

    for name in sorted(os.listdir(args.out)):
        p = os.path.join(args.out, name)
        if os.path.isfile(p) and name.endswith(".onnx"):
            manifest[name] = {"bytes": os.path.getsize(p), "sha256": sha256(p)}
    with open(os.path.join(args.out, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
