import 'package:flutter/material.dart';
import 'dart:typed_data';

import 'package:just_arduino_link/just_arduino_link.dart';

void main() {
  jalInit();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  String _version = '';
  String _cobsDemo = '';

  @override
  void initState() {
    super.initState();
    _version = jalVersion();
    _runCobsDemo();
  }

  void _runCobsDemo() {
    // Demo COBS encode/decode
    final original = Uint8List.fromList([0x01, 0x02, 0x00, 0x03, 0x04]);
    final encoded = Cobs.encode(original);
    final decoded = Cobs.decode(encoded);

    setState(() {
      _cobsDemo =
          '''
Original: ${original.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}
Encoded:  ${encoded.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}
Decoded:  ${decoded.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}
Round-trip OK: ${_listEquals(original, decoded)}
''';
    });
  }

  bool _listEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    jalCleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const textStyle = TextStyle(fontSize: 16);
    const spacerSmall = SizedBox(height: 10);
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Just Arduino Link Demo')),
        body: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Native Library Status',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                spacerSmall,
                Text('Version: $_version', style: textStyle),
                const Divider(height: 32),
                const Text(
                  'COBS Encoding Demo',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                spacerSmall,
                Text(
                  _cobsDemo,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                ),
                const Divider(height: 32),
                const Text(
                  'About',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                spacerSmall,
                const Text(
                  'Just Arduino Link provides zero-latency communication with Arduino boards '
                  'using COBS (Consistent Overhead Byte Stuffing) for reliable packet framing.',
                  style: textStyle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
