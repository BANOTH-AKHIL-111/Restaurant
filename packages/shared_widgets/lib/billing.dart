part of 'shared_widgets.dart';

const printer = MethodChannel('com.myrestaurant/printer');

class BillingList extends StatefulWidget {
  const BillingList({super.key, required this.store});
  final RestaurantStore store;
  @override
  State<BillingList> createState() => _BillingState();
}

class _BillingState extends State<BillingList> {
  String search = '';
  @override
  Widget build(BuildContext c) {
    final s = widget.store;
    final orders = [
      ...s.rows('orders').where((o) => o['status'] == 'completed'),
    ]..sort((a, b) => b['closed_at'].compareTo(a['closed_at']));
    final today = localTime(DateTime.now().toIso8601String()).substring(0, 10);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile(
          'Today’s billing',
          '${s.rows('bills').where((b) => localTime(b['created_at']).startsWith(today)).length} bills issued · ${money(sum(orders.where((o) => localTime(o['closed_at']).startsWith(today)), 'total'))} paid',
        ),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search order or table number',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => search = v.trim()),
        ),
        if (orders.isEmpty) empty('No completed orders'),
        for (final o in orders.where(
          (o) => '${o['number']} ${o['table_number'] ?? ''}'.contains(search),
        ))
          Builder(
            builder: (c) {
              final bill = s
                  .rows('bills')
                  .where((b) => b['order_id'] == o['id'])
                  .firstOrNull;
              return tile(
                '#${o['number']} · ${orderPlace(o)}',
                '${money(o['total'])} · ${bill == null ? 'Awaiting billing' : 'Bill #${bill['number']}'}',
                trailing: const Icon(Icons.receipt_long),
                onTap: () => run(c, () async {
                  final b =
                      bill ??
                      await api.rpc(
                        'operate',
                        params: {
                          'op': newOperationId(),
                          'action': 'bill',
                          'data': {'order_id': o['id']},
                        },
                      );
                  await s.refresh();
                  if (c.mounted)
                    await Navigator.push(
                      c,
                      MaterialPageRoute(
                        builder: (_) =>
                            Receipt(bill: Map<String, dynamic>.from(b!)),
                      ),
                    );
                }),
              );
            },
          ),
      ],
    );
  }
}

List<String> receiptLines(RowData bill) {
  final x = bill['snapshot'],
      o = x['order'],
      terms = o['terms'],
      payment = x['payment'];
  final splits = List<RowData>.from(x['splits']);
  String rs(int n) => money(n).replaceFirst('₹', 'Rs ');
  return [
    x['restaurant'],
    if (terms['address'] != '') terms['address'],
    if (terms['contact'] != '') terms['contact'],
    if (terms['gstin'] != '') 'GSTIN ${terms['gstin']}',
    'Bill #${bill['number']}   Order #${o['number']}',
    orderPlace(Map<String, dynamic>.from(o)),
    localTime(bill['created_at']) + ' IST',
    'Waiter: ${o['waiter_name']}',
    '',
    for (final i in x['items']) ...[
      '${i['name']}',
      '${i['quantity']} x ${rs(i['price'])} = ${rs(i['price'] * i['quantity'])}',
    ],
    '',
    'Subtotal: ${rs(o['subtotal'])}',
    'Discount: ${rs(o['discount'])}',
    'GST ${terms['gst_bps'] / 100}%${terms['inclusive'] ? ' (included)' : ''}: ${rs(o['gst'])}',
    'Total: ${rs(o['total'])}',
    for (final p in splits) '${label(p['method'])}: ${rs(p['amount'])}',
    'Cash tendered: ${rs((splits.where((p) => p['method'] == 'cash').first['amount'] as int) + (payment['change'] as int))}',
    'Change returned: ${rs(payment['change'])}',
    'Paid in full',
    'Thank you for dining with us!',
  ];
}

Future<Uint8List> document(
  String title,
  List<String> lines, {
  int? width,
}) async {
  final doc = pw.Document();
  final regular = pw.Font.ttf(
    await rootBundle.load('packages/shared_widgets/assets/DejaVuSans.ttf'),
  );
  final page = width == null
      ? PdfPageFormat.a4
      : PdfPageFormat(
          width * PdfPageFormat.mm,
          210 * PdfPageFormat.mm,
          marginAll: 4 * PdfPageFormat.mm,
        );
  doc.addPage(
    pw.MultiPage(
      maxPages: 1000,
      pageFormat: page,
      theme: pw.ThemeData.withFont(base: regular, bold: regular),
      build: (_) => [
        pw.Text(title, style: pw.TextStyle(fontSize: width == null ? 20 : 13)),
        pw.SizedBox(height: 6),
        for (final l in lines)
          pw.Text(l, style: pw.TextStyle(fontSize: width == null ? 10 : 8)),
      ],
    ),
  );
  return doc.save();
}

class Receipt extends StatefulWidget {
  const Receipt({super.key, required this.bill});
  final RowData bill;
  @override
  State<Receipt> createState() => _ReceiptState();
}

class _ReceiptState extends State<Receipt> {
  int width = 80;
  String? address, name;
  String status = 'No printer selected';
  Future<void> choose() async {
    final devices = await printer.invokeListMethod<dynamic>('paired') ?? [];
    if (!mounted) return;
    if (devices.isEmpty)
      throw StateError('Pair a Bluetooth Classic printer in Android settings');
    final f = await fields(context, 'Paired printers', [
      Field(
        'address',
        'Printer',
        options: {
          for (final d in devices) d['address'] as String: d['name'] as String,
        },
      ),
    ], submit: 'Select');
    if (f == null) return;
    setState(() {
      address = f['address'];
      name = devices.firstWhere((d) => d['address'] == address)['name'];
      status = 'Selected $name';
    });
  }

  @override
  Widget build(BuildContext c) {
    final bill = widget.bill,
        lines = receiptLines(bill),
        filename = 'Bill-${bill['number']}.pdf';
    Future<Uint8List> pdf() => document('Restaurant bill', lines, width: width);
    return Scaffold(
      appBar: AppBar(title: Text('Bill #${bill['number']}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 58, label: Text('58 mm')),
              ButtonSegment(value: 80, label: Text('80 mm')),
            ],
            selected: {width},
            onSelectionChanged: (v) => setState(() => width = v.first),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: SelectableText(lines.join('\n')),
            ),
          ),
          Text(status),
          Wrap(
            children: [
              actionButton(
                'Preview',
                Icons.picture_as_pdf,
                () => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(filename)),
                      body: PdfPreview(
                        build: (_) => pdf(),
                        canChangePageFormat: false,
                        canChangeOrientation: false,
                        allowPrinting: false,
                        allowSharing: false,
                      ),
                    ),
                  ),
                ),
              ),
              actionButton(
                'Save PDF',
                Icons.download,
                () => run(c, () async {
                  await FilePicker.platform.saveFile(
                    fileName: filename,
                    bytes: await pdf(),
                  );
                }),
              ),
              actionButton(
                'Share PDF',
                Icons.share,
                () => run(c, () async {
                  await Printing.sharePdf(
                    bytes: await pdf(),
                    filename: filename,
                  );
                }),
              ),
              actionButton(
                'Choose printer',
                Icons.bluetooth,
                () => run(c, choose),
              ),
              actionButton(
                'Print receipt',
                Icons.print,
                () => run(c, () async {
                  if (address == null) await choose();
                  if (address == null) return;
                  final cols = width == 58 ? 32 : 48;
                  final text = lines
                      .expand((l) {
                        final clean = l.replaceAll(
                          RegExp(r'[^\x20-\x7e]'),
                          '?',
                        );
                        return [
                          if (clean.isEmpty) '',
                          for (var i = 0; i < clean.length; i += cols)
                            clean.substring(
                              i,
                              math.min(i + cols, clean.length),
                            ),
                        ];
                      })
                      .join('\n');
                  setState(() => status = 'Connecting to $name…');
                  try {
                    await printer.invokeMethod('print', {
                      'address': address,
                      'bytes': Uint8List.fromList([
                        27,
                        64,
                        ...ascii.encode(text),
                        10,
                        10,
                        10,
                        29,
                        86,
                        0,
                      ]),
                    });
                    if (mounted)
                      setState(() => status = 'Receipt sent to $name');
                  } catch (e) {
                    if (mounted)
                      setState(() => status = 'Printer disconnected');
                    rethrow;
                  }
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
