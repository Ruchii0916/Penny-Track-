import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

final money = NumberFormat.currency(locale: 'en_LK', symbol: 'Rs. ', decimalDigits: 2);
final notifications = FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  await notifications.initialize(const InitializationSettings(android: android));
  await notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  runApp(const PennyTrackApp());
}

class Tx {
  Tx({required this.id, required this.title, required this.category, required this.amount,
    required this.income, required this.date});
  final String id, title, category;
  final double amount;
  final bool income;
  final DateTime date;
  Map<String, dynamic> toJson() => {'id':id,'title':title,'category':category,
    'amount':amount,'income':income,'date':date.toIso8601String()};
  factory Tx.fromJson(Map<String,dynamic> j) => Tx(id:j['id'],title:j['title'],
    category:j['category'],amount:(j['amount'] as num).toDouble(),
    income:j['income'],date:DateTime.parse(j['date']));
}

class Bill {
  Bill({required this.id, required this.title, required this.amount, required this.due});
  final String id, title;
  final double amount;
  final DateTime due;
  Map<String,dynamic> toJson()=>{'id':id,'title':title,'amount':amount,'due':due.toIso8601String()};
  factory Bill.fromJson(Map<String,dynamic> j)=>Bill(id:j['id'],title:j['title'],
    amount:(j['amount'] as num).toDouble(),due:DateTime.parse(j['due']));
}

class PennyTrackApp extends StatelessWidget {
  const PennyTrackApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PennyTrack', debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3:true, brightness:Brightness.dark,
      scaffoldBackgroundColor:const Color(0xFF081426),
      colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xFF4B9FFF),brightness:Brightness.dark),
      cardTheme:const CardThemeData(color:Color(0xFF112744), elevation:0, margin:EdgeInsets.zero),
      inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:const Color(0xFF172F4D),
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none)),
    ),
    home: const FinanceHome(),
  );
}

class FinanceHome extends StatefulWidget {
  const FinanceHome({super.key});
  @override State<FinanceHome> createState()=>_FinanceHomeState();
}
class _FinanceHomeState extends State<FinanceHome> {
  int tab=0;
  List<Tx> txs=[];
  List<Bill> bills=[];
  double dailyLimit=1000, savingsGoal=50000, savings=0;
  bool loading=true;

  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    final p=await SharedPreferences.getInstance();
    setState((){
      txs=(jsonDecode(p.getString('txs')??'[]') as List).map((e)=>Tx.fromJson(e)).toList();
      bills=(jsonDecode(p.getString('bills')??'[]') as List).map((e)=>Bill.fromJson(e)).toList();
      dailyLimit=p.getDouble('limit')??1000;
      savingsGoal=p.getDouble('goal')??50000;
      savings=p.getDouble('savings')??0;
      loading=false;
    });
  }
  Future<void> _save() async {
    final p=await SharedPreferences.getInstance();
    await p.setString('txs',jsonEncode(txs.map((e)=>e.toJson()).toList()));
    await p.setString('bills',jsonEncode(bills.map((e)=>e.toJson()).toList()));
    await p.setDouble('limit',dailyLimit); await p.setDouble('goal',savingsGoal); await p.setDouble('savings',savings);
  }
  double get income=>txs.where((e)=>e.income).fold(0,(s,e)=>s+e.amount);
  double get expenses=>txs.where((e)=>!e.income).fold(0,(s,e)=>s+e.amount);
  double get balance=>income-expenses-savings;
  double get todaySpent=>txs.where((e)=>!e.income&&DateUtils.isSameDay(e.date,DateTime.now())).fold(0,(s,e)=>s+e.amount);
  Future<void> _addTx() async {
    final result=await showDialog<Tx>(context:context,builder:(_)=>const TxDialog());
    if(result!=null){setState(()=>txs.insert(0,result));await _save();}
  }
  Future<void> _addBill() async {
    final result=await showDialog<Bill>(context:context,builder:(_)=>const BillDialog());
    if(result==null)return;
    setState(()=>bills.add(result)); await _save();
    await _scheduleReminder(result);
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Expense saved. Reminder scheduled for one day before.')));
  }
  Future<void> _scheduleReminder(Bill b) async {
    final reminder=DateTime(b.due.year,b.due.month,b.due.day).subtract(const Duration(days:1)).add(const Duration(hours:9));
    if(reminder.isBefore(DateTime.now())) return;
    const details=NotificationDetails(android:AndroidNotificationDetails(
      'upcoming_expenses','Upcoming expenses',channelDescription:'Reminders for upcoming payments',
      importance:Importance.high,priority:Priority.high));
    await notifications.zonedSchedule(b.id.hashCode, 'Payment due tomorrow',
      '${b.title} · ${money.format(b.amount)}', tz.TZDateTime.from(reminder,tz.local), details,
      androidScheduleMode:AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
  }
  Future<void> _addSavings() async {
    final c=TextEditingController();
    final v=await showDialog<double>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Add to savings'),content:TextField(controller:c,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Amount (Rs.)')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,double.tryParse(c.text)),child:const Text('Save'))]));
    if(v!=null&&v>0){setState(()=>savings+=v);await _save();}
  }
    @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final pages = [
      _dashboard(),
      _transactions(),
      _analytics(),
      _plans(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'PennyTrack',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: _addTx,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: SafeArea(child: pages[tab]),
      floatingActionButton: tab == 0 || tab == 1
          ? FloatingActionButton.extended(
              onPressed: _addTx,
              icon: const Icon(Icons.add),
              label: const Text('Add transaction'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Analysis',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note),
            label: 'Plans',
          ),
        ],
      ),
    );
  }

  Widget _dashboard() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
    children: [
      _balanceCard(),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: _stat(
              'Income',
              income,
              const Color(0xFF56D6A0),
              Icons.south_west,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _stat(
              'Expenses',
              expenses,
              const Color(0xFFFF8D9A),
              Icons.north_east,
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Today's spending limit"),
              const SizedBox(height: 8),
              Text(
                '${money.format(todaySpent)} / ${money.format(dailyLimit)}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: dailyLimit <= 0
                      ? 0
                      : (todaySpent / dailyLimit).clamp(0, 1),
                  minHeight: 9,
                  backgroundColor: const Color(0xFF294565),
                  color: todaySpent >= dailyLimit
                      ? const Color(0xFFFF8D9A)
                      : const Color(0xFF4B9FFF),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                todaySpent >= dailyLimit
                    ? 'Daily limit reached'
                    : todaySpent >= dailyLimit * .8
                        ? 'Warning: 80% of your limit used'
                        : '${money.format((dailyLimit - todaySpent).clamp(0, double.infinity))} remaining',
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'Upcoming expenses',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          TextButton(
            onPressed: () => setState(() => tab = 3),
            child: const Text('View all'),
          ),
        ],
      ),
      if (bills.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('No upcoming payments yet. Add one under Plans.'),
          ),
        )
      else
        ...bills
            .where((b) => b.due.isAfter(
                DateTime.now().subtract(const Duration(days: 1))))
            .take(3)
            .map((b) => _billTile(b)),
      const SizedBox(height: 14),
      const Text(
        'Recent transactions',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      if (txs.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Add your first income or expense.'),
          ),
        )
      else
        ...txs.take(5).map(_txTile),
    ],
  );  Widget _balanceCard() => Card(
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xFF164A83), Color(0xFF102B50)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Available balance'),
          const SizedBox(height: 8),
          Text(
            money.format(balance),
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.savings_outlined, color: Colors.white70),
              const SizedBox(width: 8),
              Text('Savings: ${money.format(savings)}'),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _stat(String title, double amount, Color color, IconData icon) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 10),
              Text(title, style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 5),
              FittedBox(
                child: Text(
                  money.format(amount),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _txTile(Tx t) => Card(
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: t.income
            ? const Color(0xFF174B3D)
            : const Color(0xFF572D3A),
        child: Icon(
          t.income ? Icons.arrow_downward : Icons.arrow_upward,
          color: t.income
              ? const Color(0xFF56D6A0)
              : const Color(0xFFFF8D9A),
        ),
      ),
      title: Text(t.title),
      subtitle: Text(
        '${t.category} • ${DateFormat('dd MMM yyyy').format(t.date)}',
      ),
      trailing: Text(
        '${t.income ? '+' : '-'}${money.format(t.amount)}',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: t.income
              ? const Color(0xFF56D6A0)
              : const Color(0xFFFF8D9A),
        ),
      ),
    ),
  );

  Widget _billTile(Bill b) => Card(
    child: ListTile(
      leading: const CircleAvatar(
        child: Icon(Icons.calendar_month),
      ),
      title: Text(b.title),
      subtitle: Text(
        'Due: ${DateFormat('dd MMM yyyy').format(b.due)}',
      ),
      trailing: Text(
        money.format(b.amount),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
  );

  Widget _transactions() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
    children: [
      const Text(
        'Transaction history',
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 12),
      if (txs.isEmpty)
        const Center(child: Text('No transactions yet.'))
      else
        ...txs.map(_txTile),
    ],
  );

  Widget _analytics() {
    final now = DateTime.now();
    final week = List.generate(7, (i) {
      final day = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: 6 - i));
      return txs.where((t) =>
          !t.income && DateUtils.isSameDay(t.date, day)).fold<double>(
            0, (sum, t) => sum + t.amount);
    });

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Weekly expense analysis',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  borderData: FlBorderData(show: false),
                  gridData: const FlGridData(show: false),
                  titlesData: FlTitlesData(
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          final d = now.subtract(
                            Duration(days: 6 - value.toInt()),
                          );
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              DateFormat('E').format(d),
                              style: const TextStyle(fontSize: 10),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(7, (i) {
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: week[i],
                          width: 15,
                          borderRadius: BorderRadius.circular(5),
                          color: const Color(0xFF4B9FFF),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _stat(
          'This week',
          week.fold<double>(0, (a, b) => a + b),
          const Color(0xFFFF8D9A),
          Icons.calendar_view_week,
        ),
        const SizedBox(height: 16),
        const Text(
          'Category breakdown',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        ..._categoryBreakdown(),
      ],
    );
  }

  List<Widget> _categoryBreakdown() {
    final categories = <String, double>{};
    for (final t in txs.where((e) => !e.income)) {
      categories[t.category] = (categories[t.category] ?? 0) + t.amount;
    }
    if (categories.isEmpty) {
      return [const ListTile(title: Text('No expense data yet.'))];
    }
    return categories.entries.map((e) => ListTile(
      title: Text(e.key),
      trailing: Text(money.format(e.value)),
    )).toList();
  }  Widget _plans() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'Upcoming expenses',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          IconButton(
            onPressed: _addBill,
            icon: const Icon(Icons.add_circle),
          ),
        ],
      ),
      if (bills.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('No upcoming expenses.'),
          ),
        )
      else
        ...bills.map(_billTile),
      const SizedBox(height: 24),
      const Text(
        'Savings goal',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Saved: ${money.format(savings)}'),
              Text('Target: ${money.format(savingsGoal)}'),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: savingsGoal <= 0
                    ? 0
                    : (savings / savingsGoal).clamp(0, 1),
                minHeight: 9,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _addSavings,
                icon: const Icon(Icons.savings),
                label: const Text('Add savings'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
      const Text(
        'Daily spending limit',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                money.format(dailyLimit),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Slider(
                value: dailyLimit.clamp(500, 50000),
                min: 500,
                max: 50000,
                divisions: 99,
                label: money.format(dailyLimit),
                onChanged: (v) => setState(() => dailyLimit = v),
                onChangeEnd: (_) => _save(),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class TxDialog extends StatefulWidget {
  const TxDialog({super.key});
  @override
  State<TxDialog> createState() => _TxDialogState();
}

class _TxDialogState extends State<TxDialog> {
  final title = TextEditingController();
  final amount = TextEditingController();
  bool income = false;
  String category = 'Food';

  final categories = [
    'Food', 'Transport', 'Shopping', 'Bills',
    'Salary', 'Business', 'Health', 'Other'
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New transaction'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount (Rs.)'),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Income'),
            value: income,
            onChanged: (v) => setState(() => income = v),
          ),
          DropdownButtonFormField<String>(
            value: category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: categories.map((c) =>
              DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (v) => setState(() => category = v ?? 'Other'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final a = double.tryParse(amount.text);
          if (title.text.trim().isEmpty || a == null || a <= 0) return;
          Navigator.pop(
            context,
            Tx(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              title: title.text.trim(),
              category: category,
              amount: a,
              income: income,
              date: DateTime.now(),
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}

class BillDialog extends StatefulWidget {
  const BillDialog({super.key});
  @override
  State<BillDialog> createState() => _BillDialogState();
}

class _BillDialogState extends State<BillDialog> {
  final title = TextEditingController();
  final amount = TextEditingController();
  DateTime due = DateTime.now().add(const Duration(days: 2));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Upcoming expense'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: title,
          decoration: const InputDecoration(labelText: 'Expense name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Amount (Rs.)'),
        ),
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Due date'),
          subtitle: Text(DateFormat('dd MMM yyyy').format(due)),
          trailing: const Icon(Icons.calendar_month),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: due,
              firstDate: DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 3650)),
            );
            if (d != null) setState(() => due = d);
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final a = double.tryParse(amount.text);
          if (title.text.trim().isEmpty || a == null || a <= 0) return;
          Navigator.pop(
            context,
            Bill(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              title: title.text.trim(),
              amount: a,
              due: due,
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}
