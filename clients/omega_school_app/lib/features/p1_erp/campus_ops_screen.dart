import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../core/workflow_form.dart';

class CampusOpsScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;
  const CampusOpsScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<CampusOpsScreen> createState() => _CampusOpsScreenState();
}

class _CampusOpsScreenState extends ConsumerState<CampusOpsScreen> {
  List<Map<String, dynamic>> _titles = [
    {'id': 't-1', 'isbn': '978-0-00-000001-1', 'title': 'Manipuri Grammar', 'author': 'Omega Press', 'copies': const []},
  ];
  List<Map<String, dynamic>> _loans = [];
  List<Map<String, dynamic>> _routes = [
    {'id': 'rt-1', 'code': 'RT-1', 'name': 'Lamphel Route', 'monthlyFee': 800},
  ];
  List<Map<String, dynamic>> _vehicles = [
    {'id': 'vh-1', 'registrationNumber': 'MN-01-DEMO-1', 'seatCapacity': 32, 'driverName': 'Tomba Driver'},
  ];
  List<Map<String, dynamic>> _items = [
    {'id': 'inv-1', 'sku': 'NB-A4', 'name': 'A4 Register', 'unit': 'pcs', 'quantityOnHand': 6, 'unitCost': 85},
  ];
  List<Map<String, dynamic>> _buildings = [
    {'id': 'hb-1', 'name': 'Kangla Boys Hostel', 'genderCategory': 'Boys', 'rooms': const []},
  ];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _titles = [];
      _routes = [];
      _vehicles = [];
      _items = [];
      _buildings = [];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  List<RecordMap> _students = [], _rides = [], _purchases = [], _beds = [];

  List<int> _tabs(AppSessionState user) {
    if (user.hasAnyRole(['SchoolAdmin','Principal'])) return [0,1,2,3];
    return [
      if (user.hasAnyRole(['Librarian'])) 0,
      if (user.hasAnyRole(['TransportClerk'])) 1,
      if (user.hasAnyRole(['Accountant'])) 2,
    ];
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    final tabs = _tabs(ref.read(appSessionProvider));
    final failed = <String>[];
    Future<void> load(String name, Future<List<RecordMap>> Function() fetch, ValueChanged<List<RecordMap>> apply) async {
      try {
        final result = await fetch();
        if (mounted) setState(() => apply(result));
      } catch (_) {
        failed.add(name);
      }
    }
    await Future.wait([
      if (tabs.contains(0) || tabs.contains(1) || tabs.contains(3))
        load('students', client.getCampusStudents, (v) => _students = v),
      if (tabs.contains(0)) ...[
        load('titles', client.getLibraryTitles, (v) => _titles = v),
        load('loans', client.getLibraryLoans, (v) => _loans = v),
      ],
      if (tabs.contains(1)) ...[
        load('routes', client.getTransportRoutes, (v) => _routes = v),
        load('vehicles', client.getTransportVehicles, (v) => _vehicles = v),
        load('assignments', client.getTransportAssignments, (v) => _rides = v),
      ],
      if (tabs.contains(2)) ...[
        load('items', client.getInventoryItems, (v) => _items = v),
        load('requests', client.getPurchaseRequests, (v) => _purchases = [for (final item in v) {...item,
          'status': const {0:'Pending',1:'Approved',2:'Rejected',3:'Received'}[item['status']] ?? item['status']}]),
      ],
      if (tabs.contains(3)) ...[
        load('buildings', client.getHostelBuildings, (v) => _buildings = v),
        load('beds', client.getHostelAllocations, (v) => _beds = v),
      ],
    ]);
    if (mounted) setState(() => _statusMsg = failed.isEmpty ? null : 'Could not refresh ${failed.join(", ")}.');
  }

  String _label(Iterable<RecordMap> rows, dynamic id, String field) =>
      rows.where((r) => r['id'] == id).firstOrNull?[field]?.toString() ?? 'Unavailable';

  List<RecordMap> get _copies => [for (final t in _titles)
    for (final c in (t['copies'] as List? ?? []).cast<RecordMap>()) {...c, 'label': "${t['title']} • ${c['barcode']}"}];
  List<RecordMap> get _rooms => [for (final b in _buildings)
    for (final r in (b['rooms'] as List? ?? []).cast<RecordMap>()) {...r, 'label': "${b['name']} • ${r['roomNumber']}"}];

  Future<void> _action(String task, [RecordMap? row]) async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (!_isLive || api == null) return;
    final body = <String,dynamic>{};
    final id = row?['id'].toString() ?? '';
    Widget text(String label, String field) => requiredValue(label, (v) => body[field] = v);
    Widget number(String label, String field, {bool money = false}) => TextFormField(
      decoration: InputDecoration(labelText: label),
      keyboardType: TextInputType.numberWithOptions(decimal: money),
      validator: (v) => money ? (parsePaise(v ?? '') == null ? 'Enter a valid amount' : null)
        : ((int.tryParse(v ?? '') ?? 0) <= 0 ? 'Enter a positive whole number' : null),
      onSaved: (v) => body[field] = money ? parsePaise(v!)! / 100 : int.parse(v!),
    );
    Widget choose(String label, String key, Iterable<RecordMap> source, String field) =>
        recordChoice(label, source, (r) => r[field].toString(), (v) => body[key] = v);
    Widget student() => recordChoice('Student', _students, (r) => "${r['fullName']} • ${r['admissionNumber']}", (v) => body['studentId'] = v);
    final fields = <Widget>[];
    late Future<RecordMap> Function() submit;
    TextEditingController? due;
    switch(task) {
      case 'Add copy':
        fields.addAll([choose('Book','titleId',_titles,'title'), text('Barcode','barcode'), text('Shelf','shelfLocation')]);
        submit = () => api.createLibraryCopy(body);
      case 'Issue book':
        due = TextEditingController(text:DateTime.now().add(const Duration(days:14)).toIso8601String().substring(0,10));
        fields.addAll([choose('Available copy','copyId',_copies.where((c) => c['status'] == 'Available'),'label'),
          student(), ModuleDateField(controller:due,label:'Due date')]);
        submit = () => api.issueLibraryLoan(body);
      case 'Return book':
        fields.addAll([Text(_label(_copies,row!['copyId'],'label')),number('Daily fine (₹)','finePerDay',money:true),
          recordChoice('Condition', [for (final v in ['Good','Damaged','Lost']) {'id':v}], (r) => r['id'].toString(), (v) => body['condition'] = v)]);
        submit = () => api.returnLibraryLoan(id,body);
      case 'Add vehicle':
        fields.addAll([text('Registration','registrationNumber'),number('Seats','seatCapacity'),text('Driver','driverName'),
          choose('Route','routeId',_routes,'name')]);
        submit = () => api.createTransportVehicle(body);
      case 'Assign seat':
        fields.addAll([student(),recordChoice('Vehicle',_vehicles.where((v) => v['routeId'] != null && v['isActive'] != false),
          (r) => "${r['registrationNumber']} • ${_label(_routes,r['routeId'],'name')}", (v) {
            body['vehicleId'] = v;
            body['routeId'] = _vehicles.firstWhere((r) => r['id'] == v)['routeId'];
          })]);
        submit = () => api.createTransportAssignment(body);
      case 'End transport':
        fields.add(Text("End transport for ${_label(_students,row!['studentId'],'fullName')}?"));
        submit = () => api.endTransportAssignment(id);
      case 'Purchase request':
        fields.addAll([choose('Item','itemId',_items,'name'),number('Quantity','requestedQuantity'),text('Reason','reason')]);
        submit = () => api.createPurchaseRequest(body);
      case 'Receive stock':
        fields.addAll([Text("Received ${row!['receivedQuantity'] ?? 0} of ${row['requestedQuantity']} × ${_label(_items,row['itemId'],'name')}"),
          number('Accepted quantity in this delivery','quantity'),text('Supplier invoice or delivery reference','invoice')]);
        submit = () => api.receivePurchaseRequest(id,delivery:body);
      case 'Approve purchase':
        fields.add(Text("${_label(_items,row!['itemId'],'name')} × ${row['requestedQuantity']} • ₹${row['estimatedTotalCost']}"));
        submit = () => api.approvePurchaseRequest(id);
      case 'Add room':
        fields.addAll([choose('Building','buildingId',_buildings,'name'),text('Room number','roomNumber'),
          number('Beds','bedCapacity'),number('Monthly fee (₹)','monthlyFee',money:true)]);
        submit = () => api.createHostelRoom(body);
      case 'Allocate bed':
        fields.addAll([student(),recordChoice('Room',_rooms,(r) => "${r['label']} • ${r['bedCapacity']} beds",(v) => body['roomId'] = v),
          number('Bed number','bedNumber')]);
        submit = () => api.createHostelAllocation(body);
      case 'Vacate bed':
        fields.add(Text("Vacate bed ${row!['bedNumber']} for ${_label(_students,row['studentId'],'fullName')}?"));
        submit = () => api.vacateHostelAllocation(id);
      default: return;
    }
    try {
      if (!await editWorkflow(context,task,Icons.domain_outlined,fields,action:task) || !mounted) return;
      if (due != null) body['dueDate'] = due.text.trim();
      final result = await submit();
      if (!mounted) return;
      await _load();
      if (mounted && _statusMsg == null) {
        setState(() => _statusMsg = task == 'Return book' ? "Book returned • ₹${result['fineAmount']} fine" : '$task completed.');
      }
    } catch(e) {
      if (mounted) setState(() => _statusMsg = '$task failed: $e');
    } finally {
      due?.dispose();
    }
  }

  Widget _button(String title, [RecordMap? row]) =>
      OutlinedButton(onPressed: () => _action(title,row),child: Text(title));

  Future<void> _addTitleDialog() async {
    final isbnCtrl = TextEditingController(text: '978-93-00000-00-${_titles.length + 1}');
    final titleCtrl = TextEditingController();
    final authorCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.domain_outlined,
        title: const Text('Add Library Title'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(textInputAction: TextInputAction.next, controller: isbnCtrl, decoration: const InputDecoration(labelText: 'ISBN')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: authorCtrl, decoration: const InputDecoration(labelText: 'Author *')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final payload = {'isbn': isbnCtrl.text.trim(), 'title': titleCtrl.text.trim(), 'author': authorCtrl.text.trim()};
    isbnCtrl.dispose();
    titleCtrl.dispose();
    authorCtrl.dispose();
    if (ok != true || (payload['title']!).isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _titles = [..._titles, {'id': 't-${_titles.length + 1}', ...payload}];
        _statusMsg = 'Added library title "${payload['title']}" (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createLibraryTitle(payload);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Added title "${payload['title']}".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed: $e');
    }
  }

  Future<void> _addRouteDialog() async {
    final codeCtrl = TextEditingController(text: 'RT-${_routes.length + 1}');
    final nameCtrl = TextEditingController();
    final feeCtrl = TextEditingController(text: '800');
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.domain_outlined,
        title: const Text('Add Transport Route'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(textInputAction: TextInputAction.next, controller: codeCtrl, decoration: const InputDecoration(labelText: 'Route Code')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Route Name *')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: feeCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Monthly Fee (INR)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final payload = {'code': codeCtrl.text.trim(), 'name': nameCtrl.text.trim(), 'monthlyFee': double.tryParse(feeCtrl.text.trim()) ?? 0};
    codeCtrl.dispose();
    nameCtrl.dispose();
    feeCtrl.dispose();
    if (ok != true || (payload['name'] as String).isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _routes = [..._routes, {'id': 'rt-${_routes.length + 1}', ...payload}];
        _statusMsg = 'Added route ${payload['name']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createTransportRoute(payload);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Added route ${payload['name']}.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed: $e');
    }
  }

  Future<void> _addItemDialog() async {
    final skuCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'pcs');
    final costCtrl = TextEditingController(text: '100');
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.domain_outlined,
        title: const Text('Add Inventory Item'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(textInputAction: TextInputAction.next, controller: skuCtrl, decoration: const InputDecoration(labelText: 'SKU *')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Item Name *')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: unitCtrl, decoration: const InputDecoration(labelText: 'Unit (pcs/kg/box)')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: costCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Unit Cost (INR)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final payload = {
      'sku': skuCtrl.text.trim(),
      'name': nameCtrl.text.trim(),
      'unit': unitCtrl.text.trim(),
      'unitCost': double.tryParse(costCtrl.text.trim()) ?? 0,
    };
    skuCtrl.dispose();
    nameCtrl.dispose();
    unitCtrl.dispose();
    costCtrl.dispose();
    if (ok != true || (payload['name'] as String).isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _items = [..._items, {'id': 'inv-${_items.length + 1}', ...payload, 'quantityOnHand': 0}];
        _statusMsg = 'Added item ${payload['name']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createInventoryItem(payload);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Added item ${payload['name']}.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed: $e');
    }
  }

  Future<void> _recordStockDialog(Map<String, dynamic> item) async {
    final qtyCtrl = TextEditingController(text: '10');
    int movementType = 0; // Receipt = 0, Issue = 1
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.domain_outlined,
          title: Text('Stock Movement — ${item['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: movementType,
                decoration: const InputDecoration(labelText: 'Movement Type'),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Receipt (Stock In)')),
                  DropdownMenuItem(value: 1, child: Text('Issue (Stock Out)')),
                ],
                onChanged: (v) => setModal(() => movementType = v ?? 0),
              ),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Quantity')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Record')),
          ],
        ),
      ),
    );
    final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
    qtyCtrl.dispose();
    if (ok != true || qty <= 0 || !mounted) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Recorded stock movement (${movementType == 0 ? '+' : '-'}$qty, demo).');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.recordStockMovement({
        'itemId': item['id'],
        'movementType': movementType,
        'quantity': qty,
        'reason': 'Campus office stock movement',
      });
      await _load();
      if (mounted) setState(() => _statusMsg = 'Recorded stock movement.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Movement failed: $e');
    }
  }

  Future<void> _addBuildingDialog() async {
    final nameCtrl = TextEditingController();
    String gender = 'Mixed';
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.domain_outlined,
          title: const Text('Add Hostel Building'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Building Name *')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: gender,
                decoration: const InputDecoration(labelText: 'Category'),
                items: ['Boys', 'Girls', 'Mixed'].map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                onChanged: (v) => setModal(() => gender = v ?? 'Mixed'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true || name.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _buildings = [..._buildings, {'id': 'hb-${_buildings.length + 1}', 'name': name, 'genderCategory': gender, 'rooms': const []}];
        _statusMsg = 'Added hostel "$name" (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createHostelBuilding({'name': name, 'genderCategory': gender});
      await _load();
      if (mounted) setState(() => _statusMsg = 'Added hostel "$name".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs(ref.watch(appSessionProvider));
    if (tabs.isEmpty) return const Center(child: Text('Campus access is unavailable.'));
    final safeTab = tabs.indexOf(widget.initialTabIndex).clamp(0,tabs.length - 1);
    return ModuleTabs(
      length: tabs.length,
      initialIndex: safeTab,
      child: Padding(
        padding: moduleInsets(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ModuleHeading('Campus Operations', icon: Icons.domain_outlined, color: const Color(0xFF74419B)),
                OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
              ],
            ),
            const SizedBox(height: 10),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                if (tabs.contains(0)) const Tab(icon: Icon(Icons.menu_book_outlined), text: 'Library'),
                if (tabs.contains(1)) const Tab(icon: Icon(Icons.directions_bus_outlined), text: 'Transport'),
                if (tabs.contains(2)) const Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Inventory'),
                if (tabs.contains(3)) const Tab(icon: Icon(Icons.bed_outlined), text: 'Hostel'),
              ],
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  if (tabs.contains(0)) ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addTitleDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Book Title')),
                      ),
                      if (_isLive) Wrap(spacing:8, children:[_button('Add copy'),_button('Issue book')]),
                      const SizedBox(height: 8),
                      ..._titles.map((t) => Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.book_outlined, color: OmegaTheme.primaryNavy),
                              title: Text('${t['title']}'),
                              subtitle: Text('ISBN: ${t['isbn']} • Author: ${t['author']}'),
                            ),
                          )),
                      if (_loans.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Text('Active / Recent Loans', style: TextStyle(fontWeight: FontWeight.w700)),
                        ..._loans.map((l) => Card(
                              child: ModuleRecord(
                                dense: true,
                                title: Text(_label(_copies,l['copyId'],'label')),
                                subtitle: Text("${_label(_students,l['studentId'],'fullName')} • Due ${l['dueDate']}"),
                                trailing: l['returnedAtUtc'] == null ? _button('Return book',l) : const Text('Returned'),
                              ),
                            )),
                      ],
                    ],
                  ),
                  if (tabs.contains(1)) ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addRouteDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Route')),
                      ),
                      if (_isLive) Wrap(spacing:8, children:[_button('Add vehicle'),_button('Assign seat')]),
                      const SizedBox(height: 8),
                      for (final r in _rides) ModuleRecord(title: Text(_label(_students,r['studentId'],'fullName')),
                        subtitle: Text(_label(_vehicles,r['vehicleId'],'registrationNumber')),trailing:_button('End transport',r)),
                      ..._routes.map((r) => Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.directions_bus, color: OmegaTheme.primaryNavy),
                              title: Text('${r['code']} • ${r['name']}'),
                              subtitle: Text('Monthly fee: ${formatInr((r['monthlyFee'] as num?) ?? 0)}'),
                              trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Active'),
                            ),
                          )),
                      ..._vehicles.map((v) => Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.local_shipping_outlined),
                              title: Text('${v['registrationNumber']}'),
                              subtitle: Text('Seats: ${v['seatCapacity']} • Driver: ${v['driverName'] ?? '-'}'),
                            ),
                          )),
                    ],
                  ),
                  if (tabs.contains(2)) ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addItemDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Inventory Item')),
                      ),
                      if (_isLive) Wrap(spacing:8, children:[_button('Purchase request')]),
                      const SizedBox(height: 8),
                      for (final r in _purchases) ModuleRecord(title: Text("${_label(_items,r['itemId'],'name')} × ${r['requestedQuantity']}"),
                        subtitle: Text("${r['reason']} • ₹${r['estimatedTotalCost']} • ${r['status']}"),
                        trailing:r['status'] == 'Pending' && r['requestedByUserId'] != ref.read(appSessionProvider).userId
                            ? _button('Approve purchase',r) : r['status'] == 'Approved' ? _button('Receive stock',r) : null),
                      ..._items.map((i) => Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.inventory_outlined, color: OmegaTheme.primaryNavy),
                              title: Text('${i['sku']} • ${i['name']}'),
                              subtitle: Text('On hand: ${i['quantityOnHand'] ?? 0} ${i['unit'] ?? 'pcs'}'),
                              trailing: Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  InrMoneyText(amount: (i['unitCost'] as num?) ?? 0),
                                  OutlinedButton(onPressed: () => _recordStockDialog(i), child: const Text('Move')),
                                ],
                              ),
                            ),
                          )),
                    ],
                  ),
                  if (tabs.contains(3)) ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addBuildingDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Hostel Building')),
                      ),
                      if (_isLive) Wrap(spacing:8, children:[_button('Add room'),_button('Allocate bed')]),
                      const SizedBox(height: 8),
                      for (final r in _beds) ModuleRecord(title:Text(_label(_students,r['studentId'],'fullName')),
                        subtitle:Text("${_label(_rooms,r['roomId'],'label')} • Bed ${r['bedNumber']}"),trailing:_button('Vacate bed',r)),
                      ..._buildings.map((b) => Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.hotel_outlined, color: OmegaTheme.primaryNavy),
                              title: Text('${b['name']}'),
                              subtitle: Text('Category: ${b['genderCategory']} • Rooms: ${(b['rooms'] as List<dynamic>? ?? []).length}'),
                              trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Active'),
                            ),
                          )),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
