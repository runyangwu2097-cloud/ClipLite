#include <windows.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <string>
#include <vector>
using namespace winrt::Windows;
std::wstring recognize(const unsigned char *bgra, int w, int h) {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    struct Finish {
        ~Finish() { winrt::uninit_apartment(); }
    } finish;
    auto engine = Media::Ocr::OcrEngine::TryCreateFromUserProfileLanguages();
    if (!engine)
        return {};
    int size = Media::Ocr::OcrEngine::MaxImageDimension() - 32;
    std::wstring text;
    for (int y = 0; y < h; y += size)
        for (int x = 0; x < w; x += size) {
            int tw = (std::min)(w - x, size), th = (std::min)(h - y, size);
            std::vector<uint8_t> bytes((tw + 32) * (th + 32) * 4, 255);
            for (int row = 0; row < th; ++row)
                memcpy(bytes.data() + ((row + 16) * (tw + 32) + 16) * 4, bgra + ((y + row) * w + x) * 4,
                       tw * 4);
            Storage::Streams::DataWriter writer;
            writer.WriteBytes(bytes);
            auto bitmap = Graphics::Imaging::SoftwareBitmap::CreateCopyFromBuffer(
                writer.DetachBuffer(), Graphics::Imaging::BitmapPixelFormat::Bgra8, tw + 32, th + 32);
            auto result = engine.RecognizeAsync(bitmap).get();
            for (auto line : result.Lines()) {
                if (!text.empty())
                    text += L"\r\n";
                text += line.Text().c_str();
            }
        }
    return text;
}
