#include <windows.h>
#include <sapi.h>
#include <wrl/client.h>

using Microsoft::WRL::ComPtr;

namespace {
bool Record(const wchar_t* text, const wchar_t* output) {
  ComPtr<ISpVoice> voice;
  ComPtr<ISpStream> stream;
  if (FAILED(CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&voice))) ||
      FAILED(CoCreateInstance(CLSID_SpStream, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&stream)))) {
    return false;
  }
  const WAVEFORMATEX format = {WAVE_FORMAT_PCM, 1, 22050, 44100, 2, 16, 0};
  if (FAILED(stream->BindToFile(output, SPFM_CREATE_ALWAYS,
                                &SPDFID_WaveFormatEx, &format, 0))) {
    return false;
  }
  // Only plain text. Synthesis targets the file, never an output device.
  const bool ok = SUCCEEDED(voice->SetOutput(stream.Get(), FALSE)) &&
                  SUCCEEDED(voice->Speak(text, SPF_IS_NOT_XML, nullptr));
  voice.Reset();
  return SUCCEEDED(stream->Close()) && ok;
}
}  // namespace

// Called from a worker isolate. The engine caches this WAV for replays.
extern "C" __declspec(dllexport) int StudioRecordNarration(
    const wchar_t* text, const wchar_t* output) {
  const HRESULT init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  if (FAILED(init) && init != RPC_E_CHANGED_MODE) return 0;
  const bool ok = Record(text, output);
  if (SUCCEEDED(init)) CoUninitialize();
  return ok ? 1 : 0;
}
