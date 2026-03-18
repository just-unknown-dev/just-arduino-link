import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:just_arduino_link/just_arduino_link.dart';

void main() {
  setUpAll(() {
    jalInit();
  });

  tearDownAll(() {
    jalCleanup();
  });

  group('Library lifecycle', () {
    test('version returns non-empty string', () {
      final version = jalVersion();
      expect(version, isNotEmpty);
      expect(version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    });
  });

  group('COBS encoding', () {
    test('max encoded size calculation', () {
      // Empty input needs 1 byte (overhead byte)
      expect(Cobs.maxEncodedSize(0), 1);
      // 1 byte input needs 2 bytes (overhead + data)
      expect(Cobs.maxEncodedSize(1), 2);
      // 254 bytes input needs 255 bytes (overhead + 254 data)
      expect(Cobs.maxEncodedSize(254), 255);
      // 255 bytes input needs 257 bytes (overhead + 254 data + overhead + 1 data)
      expect(Cobs.maxEncodedSize(255), 257);
    });

    test('encode empty data', () {
      final input = Uint8List(0);
      final encoded = Cobs.encode(input);
      expect(encoded.length, 1);
      expect(encoded[0], 0x01); // Single overhead byte
    });

    test('encode data without zeros', () {
      final input = Uint8List.fromList([0x11, 0x22, 0x33]);
      final encoded = Cobs.encode(input);
      // Should have overhead byte followed by data
      expect(encoded.length, 4);
      expect(encoded[0], 4); // Overhead: 4 bytes to end
      expect(encoded[1], 0x11);
      expect(encoded[2], 0x22);
      expect(encoded[3], 0x33);
    });

    test('encode data with zero byte', () {
      final input = Uint8List.fromList([0x11, 0x00, 0x22]);
      final encoded = Cobs.encode(input);
      // Should have: [02] 11 [02] 22
      expect(encoded.length, 4);
      expect(encoded[0], 2); // 2 bytes to next zero
      expect(encoded[1], 0x11);
      expect(encoded[2], 2); // 2 bytes to end
      expect(encoded[3], 0x22);
    });

    test('encode then decode round-trip', () {
      final original = Uint8List.fromList([
        0x01,
        0x02,
        0x00,
        0x03,
        0x04,
        0x00,
        0x00,
        0x05,
      ]);
      final encoded = Cobs.encode(original);

      // Verify no zeros in encoded output
      for (final byte in encoded) {
        expect(byte, isNot(0));
      }

      final decoded = Cobs.decode(encoded);
      expect(decoded, equals(original));
    });

    test('encode large data without zeros', () {
      // Test with data larger than 254 bytes (COBS block size)
      final input = Uint8List(300);
      for (int i = 0; i < input.length; i++) {
        input[i] = (i % 255) + 1; // Non-zero values
      }

      final encoded = Cobs.encode(input);
      final decoded = Cobs.decode(encoded);
      expect(decoded, equals(input));
    });
  });

  group('Error handling', () {
    test('JalError enum values match native codes', () {
      expect(JalError.ok.code, 0);
      expect(JalError.nullPtr.code, -1);
      expect(JalError.bufferOverflow.code, -2);
      expect(JalError.invalidEncoding.code, -3);
    });

    test('JalError.fromCode returns correct enum', () {
      expect(JalError.fromCode(0), JalError.ok);
      expect(JalError.fromCode(-1), JalError.nullPtr);
      expect(JalError.fromCode(-999), JalError.unknown);
    });
  });
}
