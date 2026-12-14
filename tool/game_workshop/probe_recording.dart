import 'dart:convert';
import 'dart:typed_data';

Uint8List recording() {
  final samples = Uint8List(15 * 1024 * 1024);
  final wav = ByteData.sublistView(samples);
  void label(int start, String text) =>
      samples.setAll(start, ascii.encode(text));
  label(0, 'RIFF');
  wav.setUint32(4, samples.length - 8, Endian.little);
  label(8, 'WAVEfmt ');
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little);
  wav.setUint16(22, 1, Endian.little);
  wav.setUint32(24, 44100, Endian.little);
  wav.setUint32(28, 88200, Endian.little);
  wav.setUint16(32, 2, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  label(36, 'data');
  wav.setUint32(40, samples.length - 44, Endian.little);
  samples.last = 42;
  return samples;
}
