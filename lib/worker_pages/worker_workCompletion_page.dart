import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:http/http.dart' as http;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:path_provider/path_provider.dart';

import 'package:city/l10n/app_localizations.dart';
import '../services/ml_model_service.dart';
import 'worker_main_page.dart';
import 'package:permission_handler/permission_handler.dart';

class WorkerWorkCompletionSuccessPage extends StatefulWidget {
  final String complaintId;
  final String supervisorId;
  final String citizenId;
  final List<String>? photos;
  final List<String>? completionPhotos;

  const WorkerWorkCompletionSuccessPage({
    super.key,
    required this.complaintId,
    required this.supervisorId,
    required this.citizenId,
    required this.photos,
    required this.completionPhotos,
  });

  @override
  State<WorkerWorkCompletionSuccessPage> createState() =>
      _WorkerWorkCompletionSuccessPageState();
}

class _WorkerWorkCompletionSuccessPageState
    extends State<WorkerWorkCompletionSuccessPage> {
  Uint8List? beforeResultBytes;
  Uint8List? afterResultBytes;
  int beforeDetectionCount = 0;
  int afterDetectionCount = 0;
  bool loading = true;
  late final MLModelService mlService;

  @override
  void initState() {
    super.initState();
    mlService = MLModelService();
    _runMLDetection();
  }

  @override
  void dispose() {
    mlService.dispose();
    super.dispose();
  }

  Future<String> _downloadFile(String url, String filename) async {
    final directory = await getTemporaryDirectory();
    final filePath = '${directory.path}/$filename';
    final response = await http.get(Uri.parse(url));
    final file = File(filePath);
    await file.writeAsBytes(response.bodyBytes);
    return filePath;
  }

  Future<void> _runMLDetection() async {
    final mlService = MLModelService();
    Map<String, dynamic>? beforeResult;
    Map<String, dynamic>? afterResult;

    try {
      if (widget.photos != null && widget.photos!.isNotEmpty) {
        final beforePath = await _downloadFile(
          widget.photos!.first,
          'before_image.jpg',
        );
        beforeResult = await mlService.detectPotholes(beforePath);
      }

      if (widget.completionPhotos != null &&
          widget.completionPhotos!.isNotEmpty) {
        final afterPath = await _downloadFile(
          widget.completionPhotos!.first,
          'after_image.jpg',
        );
        afterResult = await mlService.detectPotholes(afterPath);
      }
    } catch (e) {
      debugPrint("Error during ML detection: $e");
    }

    if (!mounted) return;
    setState(() {
      beforeResultBytes = beforeResult?['imageBytes'];
      beforeDetectionCount = beforeResult?['detectionCount'] ?? 0;
      afterResultBytes = afterResult?['imageBytes'];
      afterDetectionCount = afterResult?['detectionCount'] ?? 0;
      loading = false;
    });

    await _saveAIResultsToDatabase();
    mlService.dispose();
  }

  Future<void> _saveAIResultsToDatabase() async {
    if (beforeResultBytes == null && afterResultBytes == null) return;

    try {
      String? annotatedBeforeUrl;
      String? annotatedAfterUrl;

      if (beforeResultBytes != null) {
        final ref = FirebaseStorage.instance.ref().child(
          'annotated_photos/${widget.complaintId}_before.jpg',
        );
        await ref.putData(beforeResultBytes!);
        annotatedBeforeUrl = await ref.getDownloadURL();
      }

      if (afterResultBytes != null) {
        final ref = FirebaseStorage.instance.ref().child(
          'annotated_photos/${widget.complaintId}_after.jpg',
        );
        await ref.putData(afterResultBytes!);
        annotatedAfterUrl = await ref.getDownloadURL();
      }

      final Map<String, Object?> updateData = {
        if (annotatedBeforeUrl != null)
          'annotatedBeforePhotoUrl': annotatedBeforeUrl,
        if (annotatedAfterUrl != null)
          'annotatedAfterPhotoUrl': annotatedAfterUrl,
        'beforeDetectionCount': beforeDetectionCount,
        'afterDetectionCount': afterDetectionCount,
      };

      if (updateData.isNotEmpty) {
        await FirebaseDatabase.instance
            .ref()
            .child('complaints')
            .child(widget.complaintId)
            .update(updateData);
        debugPrint("AI results saved to database successfully.");
      }
    } catch (e) {
      debugPrint("Failed to save AI results to database: $e");
    }
  }

  // --- Download Report Function ---
  Future<void> _downloadReport(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;
    try {
      if (Platform.isAndroid) {
        // Request storage permissions
        var storageStatus = await Permission.storage.status;
        if (!storageStatus.isGranted) {
          storageStatus = await Permission.storage.request();
        }

        if (await Permission.manageExternalStorage.isDenied) {
          var manageStatus = await Permission.manageExternalStorage.request();
          if (!manageStatus.isGranted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(loc.storagePermissionDenied)),
            );
            return;
          }
        }

        if (!await Permission.storage.isGranted &&
            !await Permission.manageExternalStorage.isGranted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(loc.storagePermissionDenied)));
          return;
        }
      }

      // 1. Create PDF
      final pdf = pw.Document();
      final formattedDate = DateFormat.yMd().add_jms().format(DateTime.now());

      pdf.addPage(
        pw.MultiPage(
          build: (pw.Context context) => [
            pw.Text(
              loc.workCompletionReport,
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 16),
            pw.Text(loc.pdfComplaintId(widget.complaintId)),
            pw.Text(loc.pdfSupervisorId(widget.supervisorId)),
            pw.Text(loc.pdfCitizenId(widget.citizenId)),
            pw.Text(loc.pdfStatus),
            pw.Text(loc.pdfDate(formattedDate)),
            pw.SizedBox(height: 16),

            // Include AI Annotated Images
            if (beforeResultBytes != null) ...[
              pw.Text(
                loc.before,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 8),
              pw.Image(
                pw.MemoryImage(beforeResultBytes!),
                width: 400,
                height: 300,
                fit: pw.BoxFit.cover,
              ),
              pw.Text("$beforeDetectionCount Detections"),
              pw.SizedBox(height: 16),
            ],
            if (afterResultBytes != null) ...[
              pw.Text(
                loc.after,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 8),
              pw.Image(
                pw.MemoryImage(afterResultBytes!),
                width: 400,
                height: 300,
                fit: pw.BoxFit.cover,
              ),
              pw.Text("$afterDetectionCount Detections"),
              pw.SizedBox(height: 16),
            ],
          ],
        ),
      );

      // 2. Pick Downloads dir
      Directory? downloadsDir;
      if (Platform.isAndroid) {
        downloadsDir = Directory('/storage/emulated/0/Download');
        if (!await downloadsDir.exists()) {
          downloadsDir = await getExternalStorageDirectory();
        }
      } else if (Platform.isIOS) {
        downloadsDir = await getApplicationDocumentsDirectory();
      }
      if (downloadsDir == null) throw Exception(loc.downloadsDirNotFound);

      // 3. Write PDF
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final filePath =
          '${downloadsDir.path}/work_completion_report_${widget.complaintId}_$timestamp.pdf';
      final file = File(filePath);
      await file.writeAsBytes(await pdf.save());

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.downloaded)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.failedToDownloadReport(e.toString()))),
      );
    }
  }
  // --- End of Download Function ---

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.orange.shade700,
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 16.h),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFD1FADF),
                ),
                padding: EdgeInsets.all(24.w),
                child: Icon(
                  Icons.check,
                  color: const Color(0xFF12B76A),
                  size: 46.sp,
                ),
              ),
              SizedBox(height: 24.h),
              Text(
                loc.workMarkedAsResolved,
                style: TextStyle(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.bold,
                  color: Colors.green.shade700,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 12.h),
              Text(
                loc.completionProofSent,
                style: TextStyle(fontSize: 16.sp, color: Colors.grey.shade700),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 24.h),
              if (widget.photos != null && widget.completionPhotos != null)
                _buildProofCard(loc, widget.photos!, widget.completionPhotos!),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: Icon(Icons.share, color: Colors.white, size: 24.sp),
                  label: Text(
                    loc.shareStatus,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade700,
                    padding: EdgeInsets.symmetric(vertical: 14.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                  ),
                  onPressed: () {
                    // TODO: Implement share
                  },
                ),
              ),
              SizedBox(height: 16.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: Icon(Icons.download, color: Colors.white, size: 24.sp),
                  label: Text(
                    loc.downloadReport,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    padding: EdgeInsets.symmetric(vertical: 14.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                  ),
                  onPressed: () => _downloadReport(context),
                ),
              ),
              SizedBox(height: 16.h),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const WorkerMainPage()),
                    (route) => false,
                  );
                },
                child: Text(
                  loc.backToHome,
                  style: TextStyle(fontSize: 15.sp, color: Colors.blue),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProofCard(
    AppLocalizations loc,
    List<String> photos,
    List<String> completionPhotos,
  ) {
    return Container(
      padding: EdgeInsets.all(12.w),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        children: [
          Text(
            loc.aiVerifiedProof,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.bold,
              color: Colors.green.shade800,
            ),
          ),
          SizedBox(height: 12.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildComparisonPhoto(
                title: loc.before,
                originalImageUrl: photos.isNotEmpty ? photos.first : null,
                detectedImageBytes: beforeResultBytes,
                detectionCount: beforeDetectionCount,
              ),
              _buildComparisonPhoto(
                title: loc.after,
                originalImageUrl: completionPhotos.isNotEmpty
                    ? completionPhotos.first
                    : null,
                detectedImageBytes: afterResultBytes,
                detectionCount: afterDetectionCount,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonPhoto({
    required String title,
    String? originalImageUrl,
    Uint8List? detectedImageBytes,
    int detectionCount = 0,
  }) {
    Widget imageWidget;
    dynamic previewImageSource = detectedImageBytes ?? originalImageUrl;

    if (loading) {
      imageWidget = Container(
        width: 110.w,
        height: 110.w,
        color: Colors.grey.shade200,
        child: Center(
          child: CircularProgressIndicator(color: Colors.orange.shade700),
        ),
      );
    } else if (detectedImageBytes != null) {
      imageWidget = Image.memory(
        detectedImageBytes,
        width: 110.w,
        height: 110.w,
        fit: BoxFit.cover,
      );
    } else if (originalImageUrl != null && originalImageUrl.isNotEmpty) {
      imageWidget = Image.network(
        originalImageUrl,
        width: 110.w,
        height: 110.w,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
            const Icon(Icons.error, color: Colors.red),
      );
    } else {
      imageWidget = Container(
        width: 110.w,
        height: 110.w,
        decoration: BoxDecoration(
          color: Colors.grey.shade200,
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: const Icon(Icons.image_not_supported, color: Colors.grey),
      );
      previewImageSource = null;
    }

    return Column(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 15.sp,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
        SizedBox(height: 8.h),
        GestureDetector(
          onTap: () {
            if (previewImageSource == null) return;

            showDialog(
              context: context,
              builder: (_) => Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: EdgeInsets.all(10.w),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (previewImageSource is Uint8List)
                      Image.memory(previewImageSource)
                    else if (previewImageSource is String)
                      Image.network(previewImageSource),
                    SizedBox(height: 10.h),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        "Close",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12.r),
            child: imageWidget,
          ),
        ),
        SizedBox(height: 6.h),
        if (!loading)
          Text(
            "$detectionCount Detections",
            style: TextStyle(
              fontSize: 12.sp,
              color: detectionCount > 0
                  ? Colors.green.shade700
                  : Colors.black54,
              fontWeight: FontWeight.bold,
            ),
          ),
      ],
    );
  }
}
