/// AI models the app downloads once (in-app, when the user taps Download).
/// All inference then runs on the phone, fully offline.
///
/// The files are built by `tools/prepare_models.py` and hosted in a public
/// Hugging Face model repo at [kModelBaseUrl].
library;

/// Where the model files are downloaded from (public Hugging Face repo).
const String kModelBaseUrl =
    'https://huggingface.co/yasir390/image-upscaller-models/resolve/main';

enum ModelId { x4Max, x2Max, x4Fast, x4Anime, face, colorize }

/// True when the phone's CPU has half-precision arithmetic (ARMv8.2 "asimdhp").
/// Upscalers then use fp16 model files, which run ~1.5x faster. Set once at startup.
bool gUseFp16Models = false;

class ModelSpec {
  const ModelSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.fp32File,
    required this.fp32Bytes,
    required this.license,
    required this.secondsPerMp,
    this.fp16File,
    this.fp16Bytes,
    this.scale = 1,
  });

  final ModelId id;
  final String name;
  final String description;
  final String fp32File;
  final int fp32Bytes;
  final String? fp16File;
  final int? fp16Bytes;
  final String license;

  /// Starting guess for processing time (seconds per input megapixel, or per face for
  /// GFPGAN) measured on a Helio G85-class phone. Replaced by real timings after each job.
  final double secondsPerMp;

  bool get _fp16 => gUseFp16Models && fp16File != null;
  String get fileName => _fp16 ? fp16File! : fp32File;
  int get sizeBytes => _fp16 ? fp16Bytes! : fp32Bytes;

  /// Native upscale factor (1 for non-upscaling models).
  final int scale;

  String get url => '$kModelBaseUrl/$fileName';
  String get sizeLabel => formatBytes(sizeBytes);
}

const Map<ModelId, ModelSpec> kModels = {
  ModelId.x4Max: ModelSpec(
    id: ModelId.x4Max,
    name: 'Real-ESRGAN x4 Plus',
    description: 'Max-quality photo upscaler (×4)',
    fp32File: 'realesrgan_x4plus.onnx',
    fp32Bytes: 33723607,
    secondsPerMp: 940,
    fp16File: 'realesrgan_x4plus_fp16.onnx',
    fp16Bytes: 33748905,
    license: 'BSD-3-Clause',
    scale: 4,
  ),
  ModelId.x2Max: ModelSpec(
    id: ModelId.x2Max,
    name: 'Real-ESRGAN x2 Plus',
    description: 'Max-quality photo upscaler (×2, also used for ×8)',
    fp32File: 'realesrgan_x2plus.onnx',
    fp32Bytes: 33737739,
    secondsPerMp: 260,
    fp16File: 'realesrgan_x2plus_fp16.onnx',
    fp16Bytes: 33771948,
    license: 'BSD-3-Clause',
    scale: 2,
  ),
  ModelId.x4Fast: ModelSpec(
    id: ModelId.x4Fast,
    name: 'Real-ESRGAN General v3',
    description: 'Fast upscaler for weaker phones (×4)',
    fp32File: 'realesr_general_x4v3.onnx',
    fp32Bytes: 2451247,
    secondsPerMp: 55,
    fp16File: 'realesr_general_x4v3_fp16.onnx',
    fp16Bytes: 2444980,
    license: 'BSD-3-Clause',
    scale: 4,
  ),
  ModelId.x4Anime: ModelSpec(
    id: ModelId.x4Anime,
    name: 'Real-ESRGAN Anime 6B',
    description: 'Anime, cartoons and illustrations (×4)',
    fp32File: 'realesrgan_x4plus_anime_6b.onnx',
    fp32Bytes: 9022854,
    secondsPerMp: 280,
    fp16File: 'realesrgan_x4plus_anime_6b_fp16.onnx',
    fp16Bytes: 9029850,
    license: 'BSD-3-Clause',
    scale: 4,
  ),
  ModelId.face: ModelSpec(
    id: ModelId.face,
    name: 'GFPGAN v1.4',
    description: 'Face restoration – sharp, natural faces',
    fp32File: 'gfpgan_v1.4.onnx',
    fp32Bytes: 170268849,
    secondsPerMp: 14,
    license: 'Apache-2.0',
  ),
  ModelId.colorize: ModelSpec(
    id: ModelId.colorize,
    name: 'DDColor Tiny',
    description: 'Turns black & white photos into color',
    fp32File: 'ddcolor_tiny.onnx',
    fp32Bytes: 135616040,
    secondsPerMp: 6,
    license: 'Apache-2.0',
  ),
};

String formatBytes(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  if (bytes >= 1000 * 1000) return '${(bytes / 1e6).toStringAsFixed(0)} MB';
  if (bytes >= 1000) return '${(bytes / 1e3).toStringAsFixed(0)} KB';
  return '$bytes B';
}
