import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

final ValueNotifier<int> dbVersion = ValueNotifier<int>(0);
void bump() => dbVersion.value++;

const statuses = ['مستلم', 'قيد الإصلاح', 'جاهز للتسليم', 'تم التسليم', 'لا يمكن إصلاحه'];
const statusColors = <Color>[Colors.blueGrey, Colors.orange, Colors.green, Colors.indigo, Colors.red];
const deviceTypes = ['هاتف', 'لابتوب', 'تابلت', 'شاشة / تلفاز', 'جهاز آخر'];

const kText = 0, kNum = 1, kPhone = 2, kMulti = 3;

// ───────────── أدوات مساعدة ─────────────
String two(int n) => n.toString().padLeft(2, '0');

String plain(num n) => n == n.roundToDouble() ? n.toInt().toString() : n.toString();

String fmt(num n) {
  final neg = n < 0;
  final v = n.abs();
  final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  final dot = s.indexOf('.');
  final ip = dot < 0 ? s : s.substring(0, dot);
  final fp = dot < 0 ? '' : s.substring(dot);
  final b = StringBuffer();
  for (var i = 0; i < ip.length; i++) {
    if (i > 0 && (ip.length - i) % 3 == 0) b.write(',');
    b.write(ip[i]);
  }
  return '${neg ? '-' : ''}$b$fp';
}

String money(num n) => '${fmt(n)} ${S.get('currency')}';

String fmtDate(String? iso, {bool time = true}) {
  if (iso == null || iso.isEmpty) return '-';
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  final s = '${d.year}/${two(d.month)}/${two(d.day)}';
  return time ? '$s ${two(d.hour)}:${two(d.minute)}' : s;
}

String toLatin(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    var i = ar.indexOf(ch);
    if (i < 0) i = fa.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString().replaceAll('٫', '.');
}

double parseNum(String s) => double.tryParse(toLatin(s).replaceAll(',', '').replaceAll('،', '').trim()) ?? 0;

void snack(BuildContext c, String m) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

Future<bool> confirm(BuildContext c, String msg, {String ok = 'تأكيد'}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (d) => AlertDialog(
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

class Fld {
  final String label, init;
  final int kind;
  Fld(this.label, [this.init = '', this.kind = kText]);
}

Future<List<String>?> inputs(BuildContext c, String title, List<Fld> f, {String ok = 'حفظ'}) {
  return showDialog<List<String>>(context: c, builder: (_) => _InputsDialog(title, f, ok));
}

class _InputsDialog extends StatefulWidget {
  final String title, ok;
  final List<Fld> f;
  const _InputsDialog(this.title, this.f, this.ok);
  @override
  State<_InputsDialog> createState() => _InputsDialogState();
}

class _InputsDialogState extends State<_InputsDialog> {
  late final List<TextEditingController> _c = widget.f.map((e) => TextEditingController(text: e.init)).toList();

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  TextInputType _kb(int k) {
    switch (k) {
      case kNum:
        return const TextInputType.numberWithOptions(decimal: true);
      case kPhone:
        return TextInputType.phone;
      case kMulti:
        return TextInputType.multiline;
      default:
        return TextInputType.text;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.f.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: _c[i],
                  keyboardType: _kb(widget.f[i].kind),
                  maxLines: widget.f[i].kind == kMulti ? 3 : 1,
                  decoration: InputDecoration(labelText: widget.f[i].label, border: const OutlineInputBorder()),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _c.map((e) => e.text.trim()).toList()),
          child: Text(widget.ok),
        ),
      ],
    );
  }
}

// ───────────── قاعدة البيانات ─────────────
class AppDb {
  static Database? _db;
  static late String dir;
  static int _n = 0;

  static String get dbFile => p.join(dir, 'maintenance.db');
  static String get photosDir => p.join(dir, 'photos');
  static String photoPath(String f) => p.join(photosDir, f);

  static const _schema = [
    'CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT NOT NULL DEFAULT \'\', notes TEXT NOT NULL DEFAULT \'\')',
    'CREATE TABLE parts(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, sku TEXT NOT NULL DEFAULT \'\', qty INTEGER NOT NULL DEFAULT 0, cost REAL NOT NULL DEFAULT 0, price REAL NOT NULL DEFAULT 0, min_qty INTEGER NOT NULL DEFAULT 1)',
    'CREATE TABLE jobs(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER NOT NULL, device_type TEXT NOT NULL, model TEXT NOT NULL DEFAULT \'\', serial TEXT NOT NULL DEFAULT \'\', fault TEXT NOT NULL, accessories TEXT NOT NULL DEFAULT \'\', work_done TEXT NOT NULL DEFAULT \'\', status INTEGER NOT NULL DEFAULT 0, received_at TEXT NOT NULL, delivered_at TEXT, labor REAL NOT NULL DEFAULT 0, discount REAL NOT NULL DEFAULT 0)',
    'CREATE TABLE job_parts(id INTEGER PRIMARY KEY AUTOINCREMENT, job_id INTEGER NOT NULL, part_id INTEGER, name TEXT NOT NULL, qty INTEGER NOT NULL, cost REAL NOT NULL, price REAL NOT NULL)',
    'CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT, job_id INTEGER NOT NULL, amount REAL NOT NULL, paid_at TEXT NOT NULL, note TEXT NOT NULL DEFAULT \'\')',
    'CREATE TABLE photos(id INTEGER PRIMARY KEY AUTOINCREMENT, job_id INTEGER NOT NULL, file TEXT NOT NULL)',
    'CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT NOT NULL)',
  ];

  static Future<void> init() async {
    dir = (await getApplicationDocumentsDirectory()).path;
    await Directory(photosDir).create(recursive: true);
    await open();
  }

  static Future<Database> get db async => _db ?? await open();

  static Future<Database> open() async {
    final d = await openDatabase(dbFile, version: 1, onCreate: (d, v) async {
      for (final s in _schema) {
        await d.execute(s);
      }
    });
    _db = d;
    return d;
  }

  static Future<void> close() async {
    final d = _db;
    _db = null;
    await d?.close();
  }

  static Future<String> storePhoto(String src) async {
    final ext = p.extension(src).isEmpty ? '.jpg' : p.extension(src);
    final name = '${DateTime.now().microsecondsSinceEpoch}_${_n++}$ext';
    await Directory(photosDir).create(recursive: true);
    await File(src).copy(p.join(photosDir, name));
    return name;
  }
}

// ───────────── الإعدادات ─────────────
class S {
  static final Map<String, String> _m = {};
  static const _def = {
    'shop_name': 'مركز الصيانة',
    'shop_phone': '',
    'shop_addr': '',
    'currency': 'ريال',
    'terms':
        '١- يلزم إبراز هذا السند عند استلام الجهاز.\n٢- لا يتحمل المحل مسؤولية الأجهزة التي لم تُستلم خلال 30 يومًا من إشعار الجاهزية.\n٣- لا يشمل الضمان سوء الاستخدام أو السوائل أو الكسر بعد التسليم.',
  };

  static String get(String k) => _m[k] ?? _def[k] ?? '';

  static Future<void> load() async {
    final db = await AppDb.db;
    _m.clear();
    for (final r in await db.query('settings')) {
      _m[r['k'] as String] = r['v'] as String;
    }
  }

  static Future<void> set(String k, String v) async {
    final db = await AppDb.db;
    await db.insert('settings', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
    _m[k] = v;
  }
}

// ───────────── النماذج ─────────────
class Customer {
  final int id, jobsCount;
  final String name, phone, notes;
  Customer(this.id, this.name, this.phone, this.notes, this.jobsCount);
  factory Customer.from(Map<String, Object?> m) => Customer(
      m['id'] as int, m['name'] as String, m['phone'] as String, m['notes'] as String, (m['jobs_count'] as int?) ?? 0);
}

class Part {
  final int id, qty, minQty;
  final String name, sku;
  final double cost, price;
  Part(this.id, this.name, this.sku, this.qty, this.cost, this.price, this.minQty);
  factory Part.from(Map<String, Object?> m) => Part(m['id'] as int, m['name'] as String, m['sku'] as String,
      m['qty'] as int, (m['cost'] as num).toDouble(), (m['price'] as num).toDouble(), m['min_qty'] as int);
  bool get low => qty <= minQty;
}

class Job {
  final Map<String, Object?> m;
  Job(this.m);
  int get id => m['id'] as int;
  int get no => id + 1000;
  int get customerId => m['customer_id'] as int;
  String get cname => m['cname'] as String;
  String get cphone => m['cphone'] as String;
  String get deviceType => m['device_type'] as String;
  String get model => m['model'] as String;
  String get serial => m['serial'] as String;
  String get fault => m['fault'] as String;
  String get accessories => m['accessories'] as String;
  String get workDone => m['work_done'] as String;
  int get status => m['status'] as int;
  String get receivedAt => m['received_at'] as String;
  String? get deliveredAt => m['delivered_at'] as String?;
  double get labor => (m['labor'] as num).toDouble();
  double get discount => (m['discount'] as num).toDouble();
  double get partsPrice => (m['parts_price'] as num).toDouble();
  double get partsCost => (m['parts_cost'] as num).toDouble();
  double get paid => (m['paid'] as num).toDouble();
  double get total => labor + partsPrice - discount;
  double get remaining => total - paid;
  double get profit => total - partsCost;
  String get title => [deviceType, model].where((e) => e.isNotEmpty).join(' - ');
}

// ───────────── الاستعلامات ─────────────
class Q {
  static Future<Database> get _d => AppDb.db;
  static String _like(String q) => '%${toLatin(q.trim())}%';

  static const _jobSql = '''
SELECT j.*, c.name AS cname, c.phone AS cphone,
 (SELECT IFNULL(SUM(qty * price), 0) FROM job_parts WHERE job_id = j.id) AS parts_price,
 (SELECT IFNULL(SUM(qty * cost), 0) FROM job_parts WHERE job_id = j.id) AS parts_cost,
 (SELECT IFNULL(SUM(amount), 0) FROM payments WHERE job_id = j.id) AS paid
FROM jobs j JOIN customers c ON c.id = j.customer_id''';

  static Future<List<Job>> jobs(
      {String q = '', int? id, int? status, int? customerId, bool unpaidOnly = false, int limit = 500}) async {
    final db = await _d;
    final w = <String>[];
    final a = <Object?>[];
    if (q.trim().isNotEmpty) {
      w.add(
          '(CAST(j.id + 1000 AS TEXT) LIKE ? OR c.name LIKE ? OR c.phone LIKE ? OR j.model LIKE ? OR j.serial LIKE ? OR j.fault LIKE ? OR j.device_type LIKE ?)');
      a.addAll(List.filled(7, _like(q)));
    }
    if (id != null) {
      w.add('j.id = ?');
      a.add(id);
    }
    if (status != null) {
      w.add('j.status = ?');
      a.add(status);
    }
    if (customerId != null) {
      w.add('j.customer_id = ?');
      a.add(customerId);
    }
    final rows = await db.rawQuery(
        '$_jobSql ${w.isEmpty ? '' : 'WHERE ${w.join(' AND ')}'} ORDER BY j.id DESC LIMIT $limit', a);
    var list = rows.map((e) => Job(e)).toList();
    if (unpaidOnly) list = list.where((j) => j.remaining > 0.001).toList();
    return list;
  }

  static Future<Job?> job(int id) async {
    final l = await jobs(id: id);
    return l.isEmpty ? null : l.first;
  }

  static Future<int> createJob(Map<String, Object?> data, List<String> photoSrc, double advance) async {
    final db = await _d;
    final saved = <String>[];
    try {
      final now = DateTime.now().toIso8601String();
      return await db.transaction((t) async {
        final id = await t.insert('jobs', {...data, 'status': 0, 'received_at': now});
        for (final s in photoSrc) {
          final f = await AppDb.storePhoto(s);
          saved.add(f);
          await t.insert('photos', {'job_id': id, 'file': f});
        }
        if (advance > 0) {
          await t.insert('payments', {'job_id': id, 'amount': advance, 'paid_at': now, 'note': 'مقدم عند الاستلام'});
        }
        return id;
      });
    } catch (e) {
      for (final f in saved) {
        try {
          await File(AppDb.photoPath(f)).delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<void> updateJob(int id, Map<String, Object?> data) async {
    final db = await _d;
    await db.update('jobs', data, where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> deleteJob(int id) async {
    final db = await _d;
    final files = await db.query('photos', where: 'job_id = ?', whereArgs: [id]);
    await db.transaction((t) async {
      final ps = await t.query('job_parts', where: 'job_id = ?', whereArgs: [id]);
      for (final r in ps) {
        if (r['part_id'] != null) {
          await t.rawUpdate('UPDATE parts SET qty = qty + ? WHERE id = ?', [r['qty'], r['part_id']]);
        }
      }
      for (final tb in ['job_parts', 'payments', 'photos']) {
        await t.delete(tb, where: 'job_id = ?', whereArgs: [id]);
      }
      await t.delete('jobs', where: 'id = ?', whereArgs: [id]);
    });
    for (final r in files) {
      try {
        await File(AppDb.photoPath(r['file'] as String)).delete();
      } catch (_) {}
    }
  }

  // قطع الصيانة
  static Future<List<Map<String, Object?>>> jobParts(int jobId) async {
    final db = await _d;
    return await db.query('job_parts', where: 'job_id = ?', whereArgs: [jobId], orderBy: 'id');
  }

  static Future<void> addJobPart(int jobId,
      {int? partId, required String name, required int qty, required double cost, required double price}) async {
    final db = await _d;
    await db.transaction((t) async {
      if (partId != null) {
        final r = await t.query('parts', where: 'id = ?', whereArgs: [partId]);
        if (r.isEmpty || (r.first['qty'] as int) < qty) {
          throw 'الكمية المتوفرة في المخزون غير كافية';
        }
        await t.rawUpdate('UPDATE parts SET qty = qty - ? WHERE id = ?', [qty, partId]);
      }
      await t.insert('job_parts',
          {'job_id': jobId, 'part_id': partId, 'name': name, 'qty': qty, 'cost': cost, 'price': price});
    });
  }

  static Future<void> removeJobPart(int id) async {
    final db = await _d;
    await db.transaction((t) async {
      final r = await t.query('job_parts', where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) return;
      if (r.first['part_id'] != null) {
        await t.rawUpdate('UPDATE parts SET qty = qty + ? WHERE id = ?', [r.first['qty'], r.first['part_id']]);
      }
      await t.delete('job_parts', where: 'id = ?', whereArgs: [id]);
    });
  }

  // الدفعات
  static Future<List<Map<String, Object?>>> payments(int jobId) async {
    final db = await _d;
    return await db.query('payments', where: 'job_id = ?', whereArgs: [jobId], orderBy: 'id');
  }

  static Future<List<Map<String, Object?>>> allPayments() async {
    final db = await _d;
    return await db.query('payments');
  }

  static Future<void> addPayment(int jobId, double amount, String note) async {
    final db = await _d;
    await db.insert('payments',
        {'job_id': jobId, 'amount': amount, 'paid_at': DateTime.now().toIso8601String(), 'note': note});
  }

  static Future<void> deletePayment(int id) async {
    final db = await _d;
    await db.delete('payments', where: 'id = ?', whereArgs: [id]);
  }

  // الصور
  static Future<List<Map<String, Object?>>> photos(int jobId) async {
    final db = await _d;
    return await db.query('photos', where: 'job_id = ?', whereArgs: [jobId], orderBy: 'id');
  }

  static Future<void> addPhoto(int jobId, String src) async {
    final db = await _d;
    final f = await AppDb.storePhoto(src);
    await db.insert('photos', {'job_id': jobId, 'file': f});
  }

  static Future<void> deletePhoto(int id, String file) async {
    final db = await _d;
    await db.delete('photos', where: 'id = ?', whereArgs: [id]);
    try {
      await File(AppDb.photoPath(file)).delete();
    } catch (_) {}
  }

  // العملاء
  static Future<List<Customer>> customers({String q = ''}) async {
    final db = await _d;
    final has = q.trim().isNotEmpty;
    final rows = await db.rawQuery(
        'SELECT c.*, (SELECT COUNT(*) FROM jobs WHERE customer_id = c.id) AS jobs_count FROM customers c '
        '${has ? 'WHERE c.name LIKE ? OR c.phone LIKE ?' : ''} ORDER BY c.name',
        has ? [_like(q), _like(q)] : []);
    return rows.map((e) => Customer.from(e)).toList();
  }

  static Future<Customer?> customer(int id) async {
    final db = await _d;
    final rows = await db.rawQuery(
        'SELECT c.*, (SELECT COUNT(*) FROM jobs WHERE customer_id = c.id) AS jobs_count FROM customers c WHERE c.id = ?',
        [id]);
    return rows.isEmpty ? null : Customer.from(rows.first);
  }

  static Future<int> customerFor(String name, String phone) async {
    final db = await _d;
    var r = <Map<String, Object?>>[];
    if (phone.isNotEmpty) {
      r = await db.query('customers', where: 'phone = ?', whereArgs: [phone], limit: 1);
    }
    if (r.isEmpty) {
      r = await db.query('customers', where: 'name = ? AND phone = ?', whereArgs: [name, phone], limit: 1);
    }
    if (r.isNotEmpty) return r.first['id'] as int;
    return await db.insert('customers', {'name': name, 'phone': phone});
  }

  static Future<void> addCustomer(String name, String phone, String notes) async {
    final db = await _d;
    await db.insert('customers', {'name': name, 'phone': phone, 'notes': notes});
  }

  static Future<void> updateCustomer(int id, String name, String phone, String notes) async {
    final db = await _d;
    await db.update('customers', {'name': name, 'phone': phone, 'notes': notes}, where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> deleteCustomer(int id) async {
    final db = await _d;
    await db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  static Future<Map<int, double>> debts() async {
    final m = <int, double>{};
    for (final j in await jobs(limit: 100000, unpaidOnly: true)) {
      m[j.customerId] = (m[j.customerId] ?? 0) + j.remaining;
    }
    return m;
  }

  // المخزون
  static Future<List<Part>> parts({String q = ''}) async {
    final db = await _d;
    final has = q.trim().isNotEmpty;
    final rows = await db.query('parts',
        where: has ? 'name LIKE ? OR sku LIKE ?' : null, whereArgs: has ? [_like(q), _like(q)] : null, orderBy: 'name');
    return rows.map((e) => Part.from(e)).toList();
  }

  static Future<void> savePart(int? id, Map<String, Object?> m) async {
    final db = await _d;
    if (id == null) {
      await db.insert('parts', m);
    } else {
      await db.update('parts', m, where: 'id = ?', whereArgs: [id]);
    }
  }

  static Future<void> deletePart(int id) async {
    final db = await _d;
    await db.delete('parts', where: 'id = ?', whereArgs: [id]);
  }
}

// ───────────── النسخ الاحتياطي ─────────────
class Backup {
  static Future<String> create() async {
    await AppDb.close();
    final arc = Archive();
    try {
      final dbBytes = await File(AppDb.dbFile).readAsBytes();
      arc.addFile(ArchiveFile('maintenance.db', dbBytes.length, dbBytes));
      final dir = Directory(AppDb.photosDir);
      if (await dir.exists()) {
        await for (final e in dir.list()) {
          if (e is File) {
            final b = await e.readAsBytes();
            arc.addFile(ArchiveFile('photos/${p.basename(e.path)}', b.length, b));
          }
        }
      }
    } finally {
      await AppDb.open();
    }
    final bytes = ZipEncoder().encode(arc);
    if (bytes == null) throw 'تعذر إنشاء ملف النسخة';
    final tmp = await getTemporaryDirectory();
    final n = DateTime.now();
    final f = File(p.join(
        tmp.path, 'maintenance_backup_${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}.zip'));
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  static Future<void> restore(String path) async {
    final bytes = await File(path).readAsBytes();
    final arc = ZipDecoder().decodeBytes(bytes);
    final hasDb = arc.files.any((f) => f.isFile && f.name == 'maintenance.db');
    if (!hasDb) throw 'الملف ليس نسخة احتياطية صالحة';
    await AppDb.close();
    final safe = File('${AppDb.dbFile}.bak');
    try {
      if (await File(AppDb.dbFile).exists()) await File(AppDb.dbFile).copy(safe.path);
      await Directory(AppDb.photosDir).create(recursive: true);
      for (final f in arc.files) {
        if (!f.isFile) continue;
        final data = f.content as List<int>;
        if (f.name == 'maintenance.db') {
          await File(AppDb.dbFile).writeAsBytes(data, flush: true);
        } else if (f.name.startsWith('photos/')) {
          await File(p.join(AppDb.photosDir, p.basename(f.name))).writeAsBytes(data);
        }
      }
      await AppDb.open();
      await S.load();
    } catch (e) {
      if (await safe.exists()) {
        await AppDb.close();
        await safe.copy(AppDb.dbFile);
      }
      await AppDb.open();
      await S.load();
      rethrow;
    }
    bump();
  }
}
