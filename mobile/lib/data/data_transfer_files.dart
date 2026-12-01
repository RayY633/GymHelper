import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../l10n/app_language.dart';
import 'training_csv.dart';

class DataTransferFiles {
  Future<CsvDocument?> pickCsv() async {
    final file = await FilePicker.pickFile(
      dialogTitle: tr("載入 GymHelper CSV"),
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    if (file == null) return null;
    final length = await file.length();
    if (length != null && length > TrainingCsv.maxBytes) {
      throw FormatException(tr("CSV 不可超過 10 MB"));
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.readAsByteStream()) {
      if (builder.length + chunk.length > TrainingCsv.maxBytes) {
        throw FormatException(tr("CSV 不可超過 10 MB"));
      }
      builder.add(chunk);
    }
    return TrainingCsv.decode(utf8.decode(builder.takeBytes()));
  }

  Future<bool> saveCsv(String csv) async {
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final result = await FilePicker.saveFile(
      dialogTitle: tr("匯出 GymHelper CSV"),
      fileName: 'gymhelper_all_data_$stamp.csv',
      bytes: Uint8List.fromList(utf8.encode(csv)),
      mimeType: 'text/csv',
    );
    return result != null;
  }
}
