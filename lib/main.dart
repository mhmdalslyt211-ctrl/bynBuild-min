import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'core.dart';
import 'lists.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await AppDb.init();
    await S.load();
  } catch (e) {
    runApp(MaterialApp(home: Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('تعذر فتح قاعدة البيانات: $e'))))));
    return;
  }
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'إدارة الصيانة',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFF00695C)),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _i = 0;
  static const _titles = ['الأجهزة', 'العملاء', 'المخزون', 'التقارير', 'الإعدادات'];
  static const _tabs = <Widget>[JobsTab(), CustomersList(), PartsList(), ReportsTab(), SettingsTab()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_i]),
        actions: [
          IconButton(
            tooltip: 'بحث في كل الأقسام',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
          ),
        ],
      ),
      body: IndexedStack(index: _i, children: _tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _i,
        onDestinationSelected: (v) => setState(() => _i = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.build_outlined), selectedIcon: Icon(Icons.build), label: 'الأجهزة'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'العملاء'),
          NavigationDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2), label: 'المخزون'),
          NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: 'التقارير'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'الإعدادات'),
        ],
      ),
    );
  }
}

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});
  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _addr = TextEditingController();
  final _cur = TextEditingController();
  final _terms = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  void _fill() {
    _name.text = S.get('shop_name');
    _phone.text = S.get('shop_phone');
    _addr.text = S.get('shop_addr');
    _cur.text = S.get('currency');
    _terms.text = S.get('terms');
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _addr, _cur, _terms]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await S.set('shop_name', _name.text.trim());
      await S.set('shop_phone', toLatin(_phone.text.trim()));
      await S.set('shop_addr', _addr.text.trim());
      await S.set('currency', _cur.text.trim());
      await S.set('terms', _terms.text.trim());
      bump();
      if (mounted) snack(context, 'تم حفظ الإعدادات');
    } catch (e) {
      if (mounted) snack(context, 'تعذر الحفظ: $e');
    }
  }

  Future<void> _backup() async {
    setState(() => _busy = true);
    try {
      final path = await Backup.create();
      await Share.shareXFiles([XFile(path)], text: 'نسخة احتياطية - إدارة الصيانة');
    } catch (e) {
      if (mounted) snack(context, 'فشل النسخ الاحتياطي: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any);
      final path = r?.files.single.path;
      if (path == null) return;
      if (!mounted) return;
      final ok = await confirm(context, 'سيتم دمج النسخة المختارة واستبدال جميع البيانات الحالية. هل تريد المتابعة؟', ok: 'استعادة');
      if (!ok) return;
      setState(() => _busy = true);
      await Backup.restore(path);
      _fill();
      if (mounted) snack(context, 'تمت استعادة البيانات بنجاح');
    } catch (e) {
      if (mounted) snack(context, 'فشلت الاستعادة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _tf(TextEditingController c, String l, {int lines = 1, TextInputType? kb}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
            controller: c,
            maxLines: lines,
            keyboardType: kb,
            decoration: InputDecoration(labelText: l, border: const OutlineInputBorder())),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text('بيانات المحل (تظهر على السند والفاتورة)', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        _tf(_name, 'اسم المحل'),
        _tf(_phone, 'رقم الهاتف', kb: TextInputType.phone),
        _tf(_addr, 'العنوان'),
        _tf(_cur, 'العملة (مثال: ريال، ج.م، د.ع)'),
        _tf(_terms, 'شروط تظهر أسفل السند', lines: 5),
        FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('حفظ الإعدادات')),
        const Divider(height: 36),
        const Text('النسخ الاحتياطي', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('يشمل كل البيانات والصور. احفظ الملف في مكان آمن (واتساب، Drive، الذاكرة).'),
        const SizedBox(height: 10),
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: FilledButton.tonalIcon(onPressed: _busy ? null : _backup, icon: const Icon(Icons.backup), label: const Text('نسخ احتياطي'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton.tonalIcon(onPressed: _busy ? null : _restore, icon: const Icon(Icons.restore), label: const Text('استعادة'))),
        ]),
      ],
    );
  }
}
