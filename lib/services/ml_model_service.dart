import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

class MLModelService {
  Interpreter? _interpreter;
  bool _isModelLoaded = false;
  final String _modelAssetName = 'assets/ml/potholes_best.tflite';
  // REMOVED: No longer need a labels file name.
  List<String>? _labels;

  /// Loads the TFLite model.
  Future<void> _loadModel() async {
    if (_isModelLoaded) return;
    try {
      debugPrint("Loading model...");
      _interpreter = await Interpreter.fromAsset(_modelAssetName);

      // FIX: Since there is no labels.txt, we will hardcode the label.
      // This assumes your model's primary (or only) class is 'pothole' at index 0.
      _labels = ['pothole'];

      _isModelLoaded = true;
      debugPrint("Model loaded successfully.");
    } catch (e) {
      debugPrint("Fatal error loading model: $e");
      rethrow;
    }
  }

  /// Prepares the image for the model.
  /// Returns a flattened Float32List of normalized pixel values.
  Float32List _preprocessImage(img.Image image) {
    final resized = img.copyResize(image, width: 640, height: 640);
    final input = Float32List(1 * 640 * 640 * 3);
    int bufferIndex = 0;
    for (int y = 0; y < 640; y++) {
      for (int x = 0; x < 640; x++) {
        final pixel = resized.getPixel(x, y);
        input[bufferIndex++] = pixel.r / 255.0;
        input[bufferIndex++] = pixel.g / 255.0;
        input[bufferIndex++] = pixel.b / 255.0;
      }
    }
    return input;
  }

  /// Detect potholes and return annotated image and detection count.
  Future<Map<String, dynamic>?> detectPotholes(String imagePath) async {
    await _loadModel();
    if (!_isModelLoaded || _interpreter == null || _labels == null) {
      throw Exception("Model or labels not loaded.");
    }

    // Load image
    final rawBytes = await File(imagePath).readAsBytes();
    img.Image? original = img.decodeImage(rawBytes);
    if (original == null) return null;

    // Prepare input
    final inputTensor = _preprocessImage(original);

    // FIX 1: Update the output shape to match the model's actual output.
    final output = {
      0: List.filled(1 * 5 * 8400, 0.0).reshape([1, 5, 8400]),
    };

    // Run inference
    _interpreter!.runForMultipleInputs([
      inputTensor.reshape([1, 640, 640, 3]),
    ], output);

    // FIX 2: Update the parsing logic for the new transposed output shape.
    final detections = output[0]![0]; // Shape is now [5, 8400]
    final numDetections = detections[0].length; // Should be 8400

    int validDetectionsCount = 0; // Counter for valid detections

    // --- DEBUGGING: Find and print the maximum confidence score ---
    double maxConfidence = 0.0;
    for (int i = 0; i < numDetections; i++) {
      if (detections[4][i] > maxConfidence) {
        maxConfidence = detections[4][i];
      }
    }
    debugPrint("Max confidence score found in this image: $maxConfidence");
    // --- END DEBUGGING ---

    for (int i = 0; i < numDetections; i++) {
      final conf = detections[4][i]; // Confidence is the 5th array

      if (conf < 0.3) continue;

      validDetectionsCount++; // Increment the counter

      // --- ADD THIS DEBUG BLOCK ---
      debugPrint("--- Detection Passed Threshold ---");
      debugPrint("Confidence: $conf");
      // --- END DEBUG BLOCK ---

      // Since there's only one class, we assume it's 'pothole'
      final label = _labels![0];

      // Extract box coordinates from their respective arrays
      final cx = detections[0][i];
      final cy = detections[1][i];
      final w = detections[2][i];
      final h = detections[3][i];

      final x1 = ((cx - w / 2) * original.width).toInt().clamp(
        0,
        original.width,
      );
      final y1 = ((cy - h / 2) * original.height).toInt().clamp(
        0,
        original.height,
      );
      final x2 = ((cx + w / 2) * original.width).toInt().clamp(
        0,
        original.width,
      );
      final y2 = ((cy + h / 2) * original.height).toInt().clamp(
        0,
        original.height,
      );

      // --- ADD THIS DEBUG BLOCK ---
      debugPrint(
        "Calculated Pixel Coords (x1, y1, x2, y2): $x1, $y1, $x2, $y2",
      );
      // --- END DEBUG BLOCK ---

      // Draw bounding box
      img.drawRect(
        original,
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
        color: img.ColorRgb8(255, 0, 0), // Use ColorRgb8 constructor
        thickness: 3,
      );

      // Draw label
      img.drawString(
        original,
        "$label ${conf.toStringAsFixed(2)}", // Text to draw
        font: img
            .arial14, // Use the correct font constant with the 'font' parameter
        x: x1 + 4,
        y: y1 + 4,
        color: img.ColorRgb8(255, 0, 0), // Use ColorRgb8 constructor
      );
    }

    // FIX: Return a map containing both the image and the count.
    return {
      'imageBytes': Uint8List.fromList(img.encodeJpg(original)),
      'detectionCount': validDetectionsCount,
    };
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _isModelLoaded = false;
    debugPrint("Interpreter disposed.");
  }
}
