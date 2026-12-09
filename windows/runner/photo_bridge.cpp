#include "photo_bridge.h"

#include <flutter/method_result_functions.h>
#include <oleauto.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdint>
#include <cwctype>
#include <filesystem>
#include <fstream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <thread>

using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;

namespace {

constexpr UINT kRunOnMainMessage = WM_APP + 17;

// {E1E62521-6787-405B-A339-500715B5763F}; declared locally so older Windows
// SDKs still compile. CreateEncoder fails when the HEIF extension is absent.
const GUID kContainerFormatHeif = {
    0xe1e62521,
    0x6787,
    0x405b,
    {0xa3, 0x39, 0x50, 0x07, 0x15, 0xb5, 0x76, 0x3f}};
constexpr size_t kMaxPhotos = 1024;
constexpr size_t kMaxVisited = 20000;

const std::set<std::wstring> kPhotoExtensions = {L"jpeg", L"jpg", L"jpe",
                                                 L"jfif", L"png",  L"heic",
                                                 L"heif"};

// EXIF tag paths, tried with and without the JPEG APP1 prefix so HEIC and
// TIFF sources resolve as well.
struct TagPath {
  const wchar_t* app1;
  const wchar_t* plain;
};

const TagPath kMake = {L"/app1/ifd0/{ushort=271}", L"/ifd0/{ushort=271}"};
const TagPath kModel = {L"/app1/ifd0/{ushort=272}", L"/ifd0/{ushort=272}"};
const TagPath kLens = {L"/app1/ifd0/exif/{ushort=42036}",
                       L"/ifd0/exif/{ushort=42036}"};
const TagPath kFocal = {L"/app1/ifd0/exif/{ushort=37386}",
                        L"/ifd0/exif/{ushort=37386}"};
const TagPath kFNumber = {L"/app1/ifd0/exif/{ushort=33437}",
                          L"/ifd0/exif/{ushort=33437}"};
const TagPath kExposure = {L"/app1/ifd0/exif/{ushort=33434}",
                           L"/ifd0/exif/{ushort=33434}"};
const TagPath kIso = {L"/app1/ifd0/exif/{ushort=34855}",
                      L"/ifd0/exif/{ushort=34855}"};
const TagPath kDate = {L"/app1/ifd0/exif/{ushort=36867}",
                       L"/ifd0/exif/{ushort=36867}"};
const TagPath kBias = {L"/app1/ifd0/exif/{ushort=37380}",
                       L"/ifd0/exif/{ushort=37380}"};
const TagPath kWhiteBalance = {L"/app1/ifd0/exif/{ushort=41987}",
                               L"/ifd0/exif/{ushort=41987}"};
const TagPath kFlash = {L"/app1/ifd0/exif/{ushort=37385}",
                        L"/ifd0/exif/{ushort=37385}"};
const TagPath kOrientation = {L"/app1/ifd0/{ushort=274}",
                              L"/ifd0/{ushort=274}"};

std::wstring Widen(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int size = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                       static_cast<int>(utf8.size()), nullptr, 0);
  std::wstring out(size, 0);
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      out.data(), size);
  return out;
}

std::string Narrow(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                       static_cast<int>(wide.size()), nullptr, 0,
                                       nullptr, nullptr);
  std::string out(size, 0);
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      out.data(), size, nullptr, nullptr);
  return out;
}

std::string Trim(const std::string& value) {
  size_t begin = 0;
  size_t end = value.size();
  while (begin < end && std::isspace(static_cast<unsigned char>(value[begin]))) {
    ++begin;
  }
  while (end > begin && std::isspace(static_cast<unsigned char>(value[end - 1]))) {
    --end;
  }
  return value.substr(begin, end - begin);
}

std::string Decimal(double value) {
  char buffer[64];
  if (std::floor(value) == value) {
    std::snprintf(buffer, sizeof(buffer), "%.0f", value);
  } else {
    std::snprintf(buffer, sizeof(buffer), "%.1f", value);
  }
  return buffer;
}

std::string ExposureBias(double value) {
  if (value == 0) return "0 EV";
  char buffer[64];
  std::snprintf(buffer, sizeof(buffer), "%+.2f", value);
  std::string text = buffer;
  while (!text.empty() && text.back() == '0' &&
         text.find('.') != std::string::npos) {
    text.pop_back();
  }
  if (!text.empty() && text.back() == '.') text.pop_back();
  return text + " EV";
}

ComPtr<IWICImagingFactory> MakeFactory() {
  ComPtr<IWICImagingFactory> factory;
  const HRESULT hr = CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                      CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory));
  if (FAILED(hr)) throw std::runtime_error("无法初始化图像组件");
  return factory;
}

ComPtr<IWICBitmapDecoder> OpenDecoder(IWICImagingFactory* factory,
                                      const std::wstring& path) {
  ComPtr<IWICBitmapDecoder> decoder;
  const HRESULT hr = factory->CreateDecoderFromFilename(
      path.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand,
      &decoder);
  if (FAILED(hr)) {
    throw std::runtime_error("无法读取图片，或不是 JPEG、PNG、HEIC／HEIF");
  }
  return decoder;
}

ComPtr<IWICBitmapFrameDecode> FirstFrame(IWICBitmapDecoder* decoder) {
  ComPtr<IWICBitmapFrameDecode> frame;
  if (FAILED(decoder->GetFrame(0, &frame))) {
    throw std::runtime_error("无法读取图片，或不是 JPEG、PNG、HEIC／HEIF");
  }
  return frame;
}

bool ReadVariant(IWICMetadataQueryReader* reader, const TagPath& tag,
                 PROPVARIANT* out) {
  if (reader == nullptr) return false;
  if (SUCCEEDED(reader->GetMetadataByName(tag.app1, out))) return true;
  PropVariantInit(out);
  return SUCCEEDED(reader->GetMetadataByName(tag.plain, out));
}

std::optional<std::string> VariantString(PROPVARIANT* value) {
  if (value->vt == VT_BSTR && value->bstrVal != nullptr) {
    return Narrow(value->bstrVal);
  }
  if (value->vt == VT_LPSTR && value->pszVal != nullptr) {
    return std::string(value->pszVal);
  }
  return std::nullopt;
}

std::optional<double> VariantNumber(PROPVARIANT* value) {
  switch (value->vt) {
    case VT_UI8: {
      // WIC packs EXIF rationals as numerator (low) / denominator (high).
      const uint64_t packed = value->uhVal.QuadPart;
      const uint32_t numerator = static_cast<uint32_t>(packed & 0xFFFFFFFFull);
      const uint32_t denominator = static_cast<uint32_t>(packed >> 32);
      if (denominator == 0) return std::nullopt;
      return static_cast<double>(numerator) / static_cast<double>(denominator);
    }
    case VT_I4:
      return static_cast<double>(value->lVal);
    case VT_UI4:
      return static_cast<double>(value->ulVal);
    case VT_I2:
      return static_cast<double>(value->iVal);
    case VT_UI2:
      return static_cast<double>(value->uiVal);
    case VT_R4:
      return static_cast<double>(value->fltVal);
    case VT_R8:
      return value->dblVal;
    default:
      return std::nullopt;
  }
}

std::optional<double> TagNumber(IWICMetadataQueryReader* reader,
                                const TagPath& tag) {
  PROPVARIANT value;
  PropVariantInit(&value);
  std::optional<double> number;
  if (ReadVariant(reader, tag, &value)) number = VariantNumber(&value);
  PropVariantClear(&value);
  return number;
}

std::optional<std::string> TagText(IWICMetadataQueryReader* reader,
                                   const TagPath& tag) {
  PROPVARIANT value;
  PropVariantInit(&value);
  std::optional<std::string> text;
  if (ReadVariant(reader, tag, &value)) {
    auto raw = VariantString(&value);
    if (raw.has_value()) {
      std::string trimmed = Trim(*raw);
      if (!trimmed.empty()) text = trimmed.substr(0, 180);
    }
  }
  PropVariantClear(&value);
  return text;
}

WICBitmapTransformOptions TransformFor(int orientation) {
  switch (orientation) {
    case 2:
      return WICBitmapTransformFlipHorizontal;
    case 3:
      return WICBitmapTransformRotate180;
    case 4:
      return WICBitmapTransformFlipVertical;
    case 5:
      return static_cast<WICBitmapTransformOptions>(WICBitmapTransformRotate90 |
                                                    WICBitmapTransformFlipHorizontal);
    case 6:
      return WICBitmapTransformRotate90;
    case 7:
      return static_cast<WICBitmapTransformOptions>(WICBitmapTransformRotate270 |
                                                    WICBitmapTransformFlipHorizontal);
    case 8:
      return WICBitmapTransformRotate270;
    default:
      return WICBitmapTransformRotate0;
  }
}

std::string Sanitized(const std::string& raw, size_t max_bytes) {
  std::string cleaned;
  for (char c : raw) {
    const unsigned char uc = static_cast<unsigned char>(c);
    if (uc < 0x20 || c == '/' || c == '\\' || c == ':') {
      cleaned.push_back('-');
    } else {
      cleaned.push_back(c);
    }
  }
  size_t begin = 0;
  size_t end = cleaned.size();
  while (begin < end && (std::isspace(static_cast<unsigned char>(cleaned[begin])) ||
                         cleaned[begin] == '.')) {
    ++begin;
  }
  while (end > begin && (std::isspace(static_cast<unsigned char>(cleaned[end - 1])) ||
                         cleaned[end - 1] == '.')) {
    --end;
  }
  cleaned = cleaned.substr(begin, end - begin);
  std::string result;
  size_t bytes = 0;
  for (size_t i = 0; i < cleaned.size();) {
    const unsigned char lead = static_cast<unsigned char>(cleaned[i]);
    size_t length = 1;
    if (lead >= 0xF0) {
      length = 4;
    } else if (lead >= 0xE0) {
      length = 3;
    } else if (lead >= 0xC0) {
      length = 2;
    }
    if (bytes + length > max_bytes) break;
    result.append(cleaned, i, length);
    bytes += length;
    i += length;
  }
  return result;
}

std::wstring PreferencesPath() {
  PWSTR roaming = nullptr;
  std::wstring path;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &roaming))) {
    path = std::wstring(roaming) + L"\\Mat\\workspace-v1.json";
    CoTaskMemFree(roaming);
  }
  return path;
}

const flutter::EncodableMap* ArgsOf(const flutter::EncodableValue* value) {
  if (value == nullptr) return nullptr;
  return std::get_if<flutter::EncodableMap>(value);
}

std::string StringArg(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return {};
  const auto* text = std::get_if<std::string>(&it->second);
  return text == nullptr ? std::string() : *text;
}

std::optional<int> IntArg(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return std::nullopt;
  if (const auto* value = std::get_if<int32_t>(&it->second)) return *value;
  if (const auto* value = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*value);
  }
  return std::nullopt;
}

bool BoolArg(const flutter::EncodableMap& args, const char* key, bool fallback) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return fallback;
  if (const auto* value = std::get_if<bool>(&it->second)) return *value;
  return fallback;
}

// ------------------------------------------------------------------ inspect

flutter::EncodableValue Inspect(const std::string& path) {
  if (path.empty()) throw std::runtime_error("没有收到文件路径");
  const std::wstring wide = Widen(path);
  auto factory = MakeFactory();
  auto decoder = OpenDecoder(factory.Get(), wide);
  auto frame = FirstFrame(decoder.Get());

  UINT width = 0;
  UINT height = 0;
  frame->GetSize(&width, &height);
  if (width == 0 || height == 0) {
    throw std::runtime_error("照片尺寸无效，或超出 8000 万像素的处理上限");
  }

  ComPtr<IWICMetadataQueryReader> reader;
  frame->GetMetadataQueryReader(&reader);
  const int orientation =
      static_cast<int>(TagNumber(reader.Get(), kOrientation).value_or(1));
  if (orientation >= 5 && orientation <= 8) std::swap(width, height);
  if (width > 65535 || height > 65535 ||
      static_cast<uint64_t>(width) * height > 80000000ull) {
    throw std::runtime_error("照片尺寸无效，或超出 8000 万像素的处理上限");
  }

  flutter::EncodableMap fields;
  const auto make = TagText(reader.Get(), kMake);
  const auto model = TagText(reader.Get(), kModel);
  if (make.has_value()) fields[flutter::EncodableValue("make")] = *make;
  if (model.has_value()) {
    std::string camera = *model;
    if (make.has_value()) {
      std::string lowered_model = camera;
      std::string lowered_make = *make;
      std::transform(
          lowered_model.begin(), lowered_model.end(), lowered_model.begin(),
          [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
      std::transform(
          lowered_make.begin(), lowered_make.end(), lowered_make.begin(),
          [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
      if (lowered_model.find(lowered_make) == std::string::npos) {
        camera = *make + " " + camera;
      }
    }
    fields[flutter::EncodableValue("camera")] = camera;
  } else if (make.has_value()) {
    fields[flutter::EncodableValue("camera")] = *make;
  }

  if (const auto lens = TagText(reader.Get(), kLens)) {
    fields[flutter::EncodableValue("lens")] = *lens;
  }
  if (const auto focal = TagNumber(reader.Get(), kFocal)) {
    if (*focal > 0) {
      fields[flutter::EncodableValue("focal")] = Decimal(*focal) + " mm";
    }
  }
  if (const auto fnumber = TagNumber(reader.Get(), kFNumber)) {
    if (*fnumber > 0) {
      fields[flutter::EncodableValue("aperture")] =
          "\xC6\x92/" + Decimal(*fnumber);
    }
  }
  if (const auto exposure = TagNumber(reader.Get(), kExposure)) {
    if (*exposure > 0) {
      fields[flutter::EncodableValue("shutter")] =
          *exposure < 1 ? "1/" + Decimal(1 / *exposure) + " s"
                        : Decimal(*exposure) + " s";
    }
  }
  if (const auto iso = TagNumber(reader.Get(), kIso)) {
    if (*iso > 0) {
      fields[flutter::EncodableValue("iso")] =
          "ISO " + std::to_string(static_cast<int>(*iso));
    }
  }
  const auto date = TagText(reader.Get(), kDate);
  if (date.has_value()) fields[flutter::EncodableValue("captureDate")] = *date;
  if (const auto bias = TagNumber(reader.Get(), kBias)) {
    if (std::isfinite(*bias)) {
      fields[flutter::EncodableValue("exposureBias")] = ExposureBias(*bias);
    }
  }
  if (const auto balance = TagNumber(reader.Get(), kWhiteBalance)) {
    if (*balance == 0) fields[flutter::EncodableValue("whiteBalance")] = "自动";
    if (*balance == 1) fields[flutter::EncodableValue("whiteBalance")] = "手动";
  }
  if (const auto flash = TagNumber(reader.Get(), kFlash)) {
    const int value = static_cast<int>(*flash);
    if (value >= 0 && value <= 127) {
      fields[flutter::EncodableValue("flash")] =
          (value & 1) == 1 ? "已闪光" : "未闪光";
    }
  }
  if (orientation >= 1 && orientation <= 8) {
    fields[flutter::EncodableValue("orientation")] = std::to_string(orientation);
  }
  fields[flutter::EncodableValue("pixelSize")] =
      std::to_string(width) + " × " + std::to_string(height) + " px";

  flutter::EncodableMap result;
  result[flutter::EncodableValue("width")] = static_cast<int32_t>(width);
  result[flutter::EncodableValue("height")] = static_cast<int32_t>(height);
  result[flutter::EncodableValue("fields")] = fields;
  result[flutter::EncodableValue("hdr")] = false;
  if (date.has_value()) result[flutter::EncodableValue("date")] = *date;
  return flutter::EncodableValue(result);
}

// ------------------------------------------------------------------- decode

flutter::EncodableValue Decode(const std::string& path,
                               const std::optional<int>& edge,
                               const std::string& scratch) {
  if (path.empty()) throw std::runtime_error("没有收到文件路径");
  auto factory = MakeFactory();
  auto decoder = OpenDecoder(factory.Get(), Widen(path));
  auto frame = FirstFrame(decoder.Get());

  UINT width = 0;
  UINT height = 0;
  frame->GetSize(&width, &height);
  if (width == 0 || height == 0) {
    throw std::runtime_error("照片尺寸无效，或超出 8000 万像素的处理上限");
  }
  ComPtr<IWICMetadataQueryReader> reader;
  frame->GetMetadataQueryReader(&reader);
  const int orientation =
      static_cast<int>(TagNumber(reader.Get(), kOrientation).value_or(1));
  const bool swaps = orientation >= 5 && orientation <= 8;
  const UINT source_width = swaps ? height : width;
  const UINT source_height = swaps ? width : height;
  if (source_width > 65535 || source_height > 65535 ||
      static_cast<uint64_t>(source_width) * source_height > 80000000ull) {
    throw std::runtime_error("照片尺寸无效，或超出 8000 万像素的处理上限");
  }

  const UINT largest = std::max(source_width, source_height);
  const UINT limit =
      std::min(largest, static_cast<UINT>(std::max(1, edge.value_or(static_cast<int>(largest)))));

  ComPtr<IWICBitmapSource> source = frame;
  if (orientation != 1) {
    ComPtr<IWICBitmapFlipRotator> rotator;
    if (SUCCEEDED(factory->CreateBitmapFlipRotator(&rotator)) &&
        SUCCEEDED(rotator->Initialize(frame.Get(), TransformFor(orientation)))) {
      source = rotator;
    }
  }

  UINT target_width = source_width;
  UINT target_height = source_height;
  if (limit < largest) {
    const double scale = static_cast<double>(limit) / largest;
    target_width = std::max<UINT>(1, static_cast<UINT>(std::lround(source_width * scale)));
    target_height = std::max<UINT>(1, static_cast<UINT>(std::lround(source_height * scale)));
  }

  ComPtr<IWICBitmapSource> scaled = source;
  if (target_width != source_width || target_height != source_height) {
    ComPtr<IWICBitmapScaler> scaler;
    if (FAILED(factory->CreateBitmapScaler(&scaler)) ||
        FAILED(scaler->Initialize(source.Get(), target_width, target_height,
                                  WICBitmapInterpolationModeFant))) {
      throw std::runtime_error("照片解码失败");
    }
    scaled = scaler;
  }

  ComPtr<IWICFormatConverter> converter;
  if (FAILED(factory->CreateFormatConverter(&converter)) ||
      FAILED(converter->Initialize(scaled.Get(), GUID_WICPixelFormat32bppBGRA,
                                   WICBitmapDitherTypeNone, nullptr, 0,
                                   WICBitmapPaletteTypeCustom))) {
    throw std::runtime_error("照片解码失败");
  }

  UINT decoded_width = 0;
  UINT decoded_height = 0;
  converter->GetSize(&decoded_width, &decoded_height);
  if (limit == largest &&
      (decoded_width != source_width || decoded_height != source_height)) {
    throw std::runtime_error("解码尺寸与原图不一致，已跳过以避免降低分辨率");
  }
  const UINT stride = decoded_width * 4;
  std::vector<uint8_t> pixels(static_cast<size_t>(stride) * decoded_height);
  if (FAILED(converter->CopyPixels(nullptr, stride,
                                   static_cast<UINT>(pixels.size()),
                                   pixels.data()))) {
    throw std::runtime_error("无法分配照片缓冲区");
  }
  for (size_t i = 0; i < pixels.size(); i += 4) {
    std::swap(pixels[i], pixels[i + 2]);
  }

  flutter::EncodableMap result;
  result[flutter::EncodableValue("width")] = static_cast<int32_t>(decoded_width);
  result[flutter::EncodableValue("height")] =
      static_cast<int32_t>(decoded_height);
  if (!scratch.empty() && pixels.size() > 16u * 1024u * 1024u) {
    std::error_code code;
    const fs::path folder(scratch);
    if (fs::is_directory(folder, code)) {
      std::ofstream out(folder / L"pixels.rgba", std::ios::binary);
      out.write(reinterpret_cast<const char*>(pixels.data()),
                static_cast<std::streamsize>(pixels.size()));
      out.close();
      if (out.good()) {
        result[flutter::EncodableValue("fileBacked")] = true;
        return flutter::EncodableValue(result);
      }
    }
  }
  result[flutter::EncodableValue("pixels")] = pixels;
  return flutter::EncodableValue(result);
}


// Some Windows SDK revisions expose the encoder options bag as a separate
// overload. Pick whichever arity the installed header declares.
template <typename Encoder>
auto InitEncoder(Encoder* encoder, IWICStream* stream, int)
    -> decltype(encoder->Initialize(stream, WICBitmapEncoderNoCache, nullptr)) {
  return encoder->Initialize(stream, WICBitmapEncoderNoCache, nullptr);
}

template <typename Encoder>
auto InitEncoder(Encoder* encoder, IWICStream* stream, long)
    -> decltype(encoder->Initialize(stream, WICBitmapEncoderNoCache)) {
  return encoder->Initialize(stream, WICBitmapEncoderNoCache);
}

// ------------------------------------------------------------------- export

std::string Export(const flutter::EncodableMap& args) {
  const std::string raw_path = StringArg(args, "raw");
  const std::string source_path = StringArg(args, "source");
  const std::string directory = StringArg(args, "directory");
  if (raw_path.empty() || source_path.empty() || directory.empty()) {
    throw std::runtime_error("没有收到文件路径");
  }
  const int width = IntArg(args, "width").value_or(0);
  const int height = IntArg(args, "height").value_or(0);
  if (width <= 0 || height <= 0 || width > 16384 || height > 16384 ||
      static_cast<int64_t>(width) * height > 80000000ll) {
    throw std::runtime_error("导出尺寸超过当前支持的范围");
  }
  const std::string format = StringArg(args, "format").empty()
                                 ? std::string("jpeg")
                                 : StringArg(args, "format");
  GUID container;
  std::wstring extension;
  bool lossy = false;
  if (format == "jpeg") {
    container = GUID_ContainerFormatJpeg;
    extension = L"jpg";
    lossy = true;
  } else if (format == "png") {
    container = GUID_ContainerFormatPng;
    extension = L"png";
  } else if (format == "tiff") {
    container = GUID_ContainerFormatTiff;
    extension = L"tiff";
  } else if (format == "heic") {
    container = kContainerFormatHeif;
    extension = L"heic";
    lossy = true;
  } else {
    throw std::runtime_error("不支持的成片格式");
  }

  const size_t expected = static_cast<size_t>(width) * height * 4;
  std::ifstream raw(Widen(raw_path), std::ios::binary);
  if (!raw) throw std::runtime_error("成片缓冲区不完整");
  std::vector<uint8_t> pixels(expected);
  raw.read(reinterpret_cast<char*>(pixels.data()),
           static_cast<std::streamsize>(expected));
  if (static_cast<size_t>(raw.gcount()) != expected) {
    throw std::runtime_error("成片缓冲区不完整");
  }
  raw.close();
  for (size_t i = 0; i < pixels.size(); i += 4) {
    std::swap(pixels[i], pixels[i + 2]);
  }

  auto factory = MakeFactory();
  ComPtr<IWICBitmapEncoder> encoder;
  if (FAILED(factory->CreateEncoder(container, nullptr, &encoder))) {
    std::string name = Narrow(extension);
    for (auto& c : name) c = static_cast<char>(::toupper(c));
    throw std::runtime_error("本机系统不支持编码 " + name);
  }

  const fs::path folder(Widen(directory));
  std::error_code code;
  fs::create_directories(folder, code);
  const fs::path temp =
      folder / (L".mat-" + std::to_wstring(::GetTickCount64()) + L".part");
  ComPtr<IWICStream> stream;
  if (FAILED(factory->CreateStream(&stream)) ||
      FAILED(stream->InitializeFromFilename(temp.c_str(), GENERIC_WRITE))) {
    throw std::runtime_error("无法写入目标文件夹，请检查权限和磁盘空间");
  }
  if (FAILED(InitEncoder(encoder.Get(), stream.Get(), 0))) {
    throw std::runtime_error("无法写入目标文件夹，请检查权限和磁盘空间");
  }

  ComPtr<IWICBitmapFrameEncode> frame;
  ComPtr<IPropertyBag2> bag;
  if (FAILED(encoder->CreateNewFrame(&frame, &bag))) {
    throw std::runtime_error("成片编码失败，请检查目标文件夹或磁盘空间");
  }
  if (lossy) {
    const int quality = std::min(100, std::max(55, IntArg(args, "jpegQuality").value_or(95)));
    PROPBAG2 option = {};
    option.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
    VARIANT value;
    VariantInit(&value);
    value.vt = VT_R4;
    value.fltVal = static_cast<float>(quality) / 100.0f;
    bag->Write(1, &option, &value);
    VariantClear(&value);
  }
  if (FAILED(frame->Initialize(bag.Get()))) {
    throw std::runtime_error("成片编码失败，请检查目标文件夹或磁盘空间");
  }

  ComPtr<IWICBitmap> bitmap;
  if (FAILED(factory->CreateBitmapFromMemory(
          static_cast<UINT>(width), static_cast<UINT>(height),
          GUID_WICPixelFormat32bppBGRA, static_cast<UINT>(width * 4),
          static_cast<UINT>(pixels.size()), pixels.data(), &bitmap))) {
    throw std::runtime_error("成片缓冲区不完整");
  }

  if (BoolArg(args, "preserve", false) && format != "png") {
    try {
      auto source_decoder = OpenDecoder(factory.Get(), Widen(source_path));
      auto source_frame = FirstFrame(source_decoder.Get());
      ComPtr<IWICMetadataQueryReader> source_reader;
      source_frame->GetMetadataQueryReader(&source_reader);
      ComPtr<IWICMetadataQueryWriter> writer;
      frame->GetMetadataQueryWriter(&writer);
      if (writer) {
        const TagPath tags[] = {kMake,    kModel,  kLens,  kFocal,
                                kFNumber, kExposure, kIso, kDate};
        for (const TagPath& tag : tags) {
          PROPVARIANT variant;
          PropVariantInit(&variant);
          if (SUCCEEDED(source_reader->GetMetadataByName(tag.plain, &variant)) ||
              SUCCEEDED(source_reader->GetMetadataByName(tag.app1, &variant))) {
            writer->SetMetadataByName(tag.app1, &variant);
          }
          PropVariantClear(&variant);
        }
      }
    } catch (const std::exception&) {
      // Metadata is best effort; the encoded frame itself stays valid.
    }
  }

  if (FAILED(frame->WriteSource(bitmap.Get(), nullptr)) ||
      FAILED(frame->Commit()) || FAILED(encoder->Commit())) {
    throw std::runtime_error("成片编码失败，请检查目标文件夹或磁盘空间");
  }
  stream.Reset();
  encoder.Reset();
  frame.Reset();

  // File name: mirror the macOS rules (stem + optional suffix, never overwrite).
  std::string original = Narrow(fs::path(Widen(source_path)).stem().wstring());
  if (original.size() > 64) original = original.substr(0, 64);
  const std::string suffix = Sanitized(StringArg(args, "filenameSuffix"), 20);
  const std::string tail = suffix.empty() ? "" : "-" + suffix;
  const size_t base_limit = 196 - tail.size();
  std::string base = Sanitized(StringArg(args, "filenameStem"), base_limit);
  if (base.empty()) base = Sanitized(original + "-framed", base_limit);
  if (base.empty()) base = "Mat-framed";
  const std::wstring stem = Widen(base + tail);
  const std::wstring source_full = fs::path(Widen(source_path)).wstring();

  for (int index = 0; index < 10000; ++index) {
    const std::wstring name =
        stem + (index == 0 ? L"" : L"-" + std::to_wstring(index + 1)) + L"." +
        extension;
    const fs::path output = folder / name;
    if (output.wstring() == source_full) continue;
    if (::MoveFileExW(temp.c_str(), output.c_str(), 0) != 0) {
      return Narrow(output.wstring());
    }
    if (::GetLastError() != ERROR_ALREADY_EXISTS) {
      ::DeleteFileW(temp.c_str());
      throw std::runtime_error("无法写入目标文件夹，请检查权限和磁盘空间");
    }
  }
  ::DeleteFileW(temp.c_str());
  throw std::runtime_error("同名文件过多，无法生成新文件名");
}

// --------------------------------------------------------------- expansion

std::vector<std::string> ExpandPhotoInputs(const std::vector<std::string>& paths,
                                           bool recursive) {
  if (paths.size() > kMaxPhotos) {
    throw std::runtime_error("一次最多可以导入 1024 个文件");
  }
  std::vector<std::string> expanded;
  std::set<std::string> seen;
  size_t visited = 0;

  for (const std::string& input : paths) {
    if (input.empty()) continue;
    std::error_code code;
    const fs::path root(Widen(input));
    if (!fs::is_directory(root, code)) {
      if (seen.insert(input).second) expanded.push_back(input);
      continue;
    }
    std::vector<std::string> matched;
    const auto options = recursive
                             ? fs::directory_options::skip_permission_denied
                             : fs::directory_options::skip_permission_denied;
    if (recursive) {
      for (fs::recursive_directory_iterator it(root, options, code), end;
           it != end && !code; it.increment(code)) {
        if (++visited > kMaxVisited) {
          throw std::runtime_error("文件夹包含过多项目，请分批拖入");
        }
        std::error_code entry_code;
        if (it->is_regular_file(entry_code)) {
          std::wstring ext = it->path().extension().wstring();
          if (!ext.empty() && ext.front() == L'.') ext.erase(ext.begin());
          std::transform(ext.begin(), ext.end(), ext.begin(),
                         [](wchar_t c) { return static_cast<wchar_t>(::towlower(c)); });
          if (kPhotoExtensions.count(ext) > 0) {
            matched.push_back(Narrow(it->path().wstring()));
            if (matched.size() > kMaxPhotos) {
              throw std::runtime_error("文件夹中的照片太多，一次最多可导入 1024 张");
            }
          }
        }
      }
    } else {
      for (fs::directory_iterator it(root, options, code), end; it != end && !code;
           it.increment(code)) {
        if (++visited > kMaxVisited) {
          throw std::runtime_error("文件夹包含过多项目，请分批拖入");
        }
        std::error_code entry_code;
        if (it->is_regular_file(entry_code)) {
          std::wstring ext = it->path().extension().wstring();
          if (!ext.empty() && ext.front() == L'.') ext.erase(ext.begin());
          std::transform(ext.begin(), ext.end(), ext.begin(),
                         [](wchar_t c) { return static_cast<wchar_t>(::towlower(c)); });
          if (kPhotoExtensions.count(ext) > 0) {
            matched.push_back(Narrow(it->path().wstring()));
            if (matched.size() > kMaxPhotos) {
              throw std::runtime_error("文件夹中的照片太多，一次最多可导入 1024 张");
            }
          }
        }
      }
    }
    std::sort(matched.begin(), matched.end());
    for (const std::string& item : matched) {
      if (!seen.insert(item).second) continue;
      if (expanded.size() >= kMaxPhotos) {
        throw std::runtime_error("文件夹中的照片太多，一次最多可导入 1024 张");
      }
      expanded.push_back(item);
    }
  }
  return expanded;
}

// ------------------------------------------------------------- preferences

std::optional<std::string> ReadPreferences() {
  const std::wstring path = PreferencesPath();
  if (path.empty()) return std::nullopt;
  std::ifstream in(path, std::ios::binary);
  if (!in) return std::nullopt;
  std::ostringstream buffer;
  buffer << in.rdbuf();
  return buffer.str();
}

void WritePreferences(const std::string& content) {
  if (content.size() > 16000000) {
    throw std::runtime_error("本地设置过大，无法保存");
  }
  const std::wstring path = PreferencesPath();
  if (path.empty()) throw std::runtime_error("无法保存本地设置");
  std::error_code code;
  fs::create_directories(fs::path(path).parent_path(), code);
  std::ofstream out(path, std::ios::binary | std::ios::trunc);
  if (!out) throw std::runtime_error("无法保存本地设置");
  out.write(content.data(), content.size());
  out.close();
  if (!out.good()) throw std::runtime_error("无法保存本地设置");
}

std::string SaveTemplate(const flutter::EncodableMap& args) {
  const std::string directory = StringArg(args, "directory");
  const std::string name = StringArg(args, "name");
  const std::string content = StringArg(args, "content");
  if (directory.empty() || content.empty()) {
    throw std::runtime_error("没有收到模板内容");
  }
  std::string stem = Sanitized(name, 120);
  if (stem.empty()) stem = "Mat 模板";
  const fs::path folder(Widen(directory));
  std::error_code code;
  fs::create_directories(folder, code);
  for (int n = 1; n <= 999; ++n) {
    const std::wstring suffix = n == 1 ? L"" : L" (" + std::to_wstring(n) + L")";
    const fs::path output = folder / (Widen(stem) + suffix + L".mat-template.json");
    if (fs::exists(output, code)) continue;
    std::ofstream out(output, std::ios::binary | std::ios::trunc);
    if (!out) throw std::runtime_error("无法写入模板文件");
    out.write(content.data(), content.size());
    out.close();
    if (!out.good()) throw std::runtime_error("无法写入模板文件");
    return Narrow(output.wstring());
  }
  throw std::runtime_error("同名模板文件过多");
}

}  // namespace

PhotoBridge::PhotoBridge(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<Encodable>>(
      messenger, "com.hxwatermark/photos",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const Call& call, std::unique_ptr<Result> result) {
        HandleMethodCall(call, std::move(result));
      });
}

PhotoBridge::~PhotoBridge() = default;

void PhotoBridge::PostToMain(std::function<void()> task) {
  auto* heap = new std::function<void()>(std::move(task));
  ::PostMessageW(window_, kRunOnMainMessage, 0,
                 reinterpret_cast<LPARAM>(heap));
}

bool PhotoBridge::HandleMessage(HWND window, UINT message, WPARAM wparam,
                                LPARAM lparam) {
  (void)window;
  (void)wparam;
  if (message != kRunOnMainMessage) return false;
  auto* task = reinterpret_cast<std::function<void()>*>(lparam);
  if (task != nullptr) {
    (*task)();
    delete task;
  }
  return true;
}

void PhotoBridge::HandleMethodCall(const Call& call,
                                   std::unique_ptr<Result> result) {
  const std::string& method = call.method_name();
  const flutter::EncodableMap* args = ArgsOf(call.arguments());

  if (method == "choosePhotos" || method == "chooseDirectory" ||
      method == "chooseLogo" || method == "choosePresetFiles") {
    int kind = 0;
    if (method == "chooseDirectory") kind = 1;
    if (method == "chooseLogo") kind = 2;
    if (method == "choosePresetFiles") kind = 3;
    Choose(kind, std::move(result));
    return;
  }
  if (method == "suggestedExportDirectory") {
    result->Success(Encodable());
    return;
  }
  if (method == "reveal") {
    const std::string path = args == nullptr ? "" : StringArg(*args, "path");
    if (!path.empty()) {
      const std::wstring wide = Widen(path);
      std::error_code code;
      if (fs::is_directory(wide, code)) {
        ::ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr, nullptr,
                        SW_SHOWNORMAL);
      } else {
        const std::wstring argument = L"/select,\"" + wide + L"\"";
        ::ShellExecuteW(nullptr, L"open", L"explorer.exe", argument.c_str(),
                        nullptr, SW_SHOWNORMAL);
      }
    }
    result->Success(Encodable());
    return;
  }

  // Heavy work runs off the platform thread; the reply is posted back. The
  // call arguments are copied because `call` dies with this frame.
  auto shared_args = std::make_shared<flutter::EncodableMap>(
      args == nullptr ? flutter::EncodableMap() : *args);
  auto shared_result = std::shared_ptr<Result>(result.release());
  std::thread([this, method, shared_args, shared_result]() {
    const flutter::EncodableMap* args = shared_args.get();
    ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    try {
      Encodable value;
      if (method == "inspect") {
        value = Inspect(args == nullptr ? "" : StringArg(*args, "path"));
      } else if (method == "decode") {
        value = Decode(args == nullptr ? "" : StringArg(*args, "path"),
                       args == nullptr ? std::nullopt : IntArg(*args, "edge"),
                       args == nullptr ? "" : StringArg(*args, "scratch"));
      } else if (method == "export") {
        if (args == nullptr) throw std::runtime_error("没有收到导出参数");
        value = Encodable(Export(*args));
      } else if (method == "expandPhotoInputs") {
        std::vector<std::string> paths;
        if (args != nullptr) {
          const auto it = args->find(flutter::EncodableValue("paths"));
          if (it != args->end()) {
            if (const auto* list = std::get_if<flutter::EncodableList>(&it->second)) {
              for (const auto& item : *list) {
                if (const auto* text = std::get_if<std::string>(&item)) {
                  paths.push_back(*text);
                }
              }
            }
          }
        }
        const bool recursive =
            args == nullptr ? true : BoolArg(*args, "recursive", true);
        const auto expanded = ExpandPhotoInputs(paths, recursive);
        flutter::EncodableList list;
        list.reserve(expanded.size());
        for (const auto& item : expanded) list.push_back(Encodable(item));
        value = Encodable(list);
      } else if (method == "readPreferences") {
        const auto preferences = ReadPreferences();
        value = preferences.has_value() ? Encodable(*preferences) : Encodable();
      } else if (method == "writePreferences") {
        if (args == nullptr) throw std::runtime_error("没有收到设置内容");
        WritePreferences(StringArg(*args, "value"));
        value = Encodable();
      } else if (method == "saveTemplate") {
        if (args == nullptr) throw std::runtime_error("没有收到模板内容");
        value = Encodable(SaveTemplate(*args));
      } else {
        PostToMain([shared_result]() { shared_result->NotImplemented(); });
        ::CoUninitialize();
        return;
      }
      PostToMain([shared_result, value]() { shared_result->Success(value); });
    } catch (const std::exception& error) {
      const std::string message = error.what();
      PostToMain([shared_result, message]() {
        shared_result->Error("photo_io", message);
      });
    }
    ::CoUninitialize();
  }).detach();
}

void PhotoBridge::Choose(int kind, std::unique_ptr<Result> result) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_ALL,
                              IID_PPV_ARGS(&dialog)))) {
    result->Error("photo_io", "无法打开文件选择器");
    return;
  }
  DWORD options = 0;
  dialog->GetOptions(&options);
  options |= FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST;
  if (kind == 1) {
    options |= FOS_PICKFOLDERS;
  } else {
    options |= FOS_FILEMUSTEXIST;
    if (kind == 0 || kind == 3) options |= FOS_ALLOWMULTISELECT;
  }
  dialog->SetOptions(options);

  if (kind == 0) {
    dialog->SetTitle(L"选择已经处理好的照片");
    const COMDLG_FILTERSPEC filters[] = {
        {L"JPEG / PNG / HEIC", L"*.jpg;*.jpeg;*.jpe;*.jfif;*.png;*.heic;*.heif"},
        {L"所有文件", L"*.*"},
    };
    dialog->SetFileTypes(2, filters);
  } else if (kind == 1) {
    dialog->SetTitle(L"选择导出文件夹");
  } else if (kind == 2) {
    dialog->SetTitle(L"选择透明 PNG 标识");
    const COMDLG_FILTERSPEC filters[] = {
        {L"PNG", L"*.png"},
        {L"所有文件", L"*.*"},
    };
    dialog->SetFileTypes(2, filters);
  } else {
    dialog->SetTitle(L"选择从 Mat 导出的个人模板 JSON");
    const COMDLG_FILTERSPEC filters[] = {
        {L"Mat 模板", L"*.json"},
        {L"所有文件", L"*.*"},
    };
    dialog->SetFileTypes(2, filters);
  }

  if (FAILED(dialog->Show(window_))) {
    if (kind == 0 || kind == 3) {
      result->Success(Encodable(flutter::EncodableList()));
    } else {
      result->Success(Encodable());
    }
    return;
  }

  ComPtr<IShellItemArray> items;
  if (FAILED(dialog->GetResults(&items))) {
    result->Error("photo_io", "无法读取所选文件");
    return;
  }
  DWORD count = 0;
  items->GetCount(&count);
  flutter::EncodableList paths;
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    if (FAILED(items->GetItemAt(i, &item))) continue;
    PWSTR path = nullptr;
    if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) &&
        path != nullptr) {
      paths.push_back(Encodable(Narrow(path)));
      CoTaskMemFree(path);
    }
  }
  if (kind == 0 || kind == 3) {
    result->Success(Encodable(paths));
  } else {
    result->Success(paths.empty() ? Encodable()
                                  : Encodable(paths.front()));
  }
}
