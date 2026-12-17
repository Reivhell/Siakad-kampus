import 'package:flutter/material.dart';

import '../../shared/api_client.dart';

const _hari = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

const _bulan = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

String hariLabel(int hari) =>
    hari >= 1 && hari <= 7 ? _hari[hari - 1] : '-';

String dua(int n) => n.toString().padLeft(2, '0');

String formatTanggal(DateTime d) =>
    '${dua(d.day)}-${dua(d.month)}-${d.year}';

String formatTanggalPendek(DateTime d) =>
    '${dua(d.day)} ${_bulan[d.month - 1]} ${d.year}';

String formatTanggalJam(DateTime d) =>
    '${formatTanggalPendek(d)} ${dua(d.hour)}:${dua(d.minute)}';

String errorMessage(Object error) {
  if (error is ApiException) return error.message;
  if (error is FormatException) return error.message;
  return error.toString();
}

Future<bool> dialogKonfirmasi(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Lanjutkan',
  String cancelLabel = 'Batal',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: cs.error,
                    foregroundColor: cs.onError,
                  )
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result == true;
}
