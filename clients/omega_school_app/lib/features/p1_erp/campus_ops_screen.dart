import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final titles = await client.getLibraryTitles();
      final loans = await client.getLibraryLoans();
      final routes = await client.getTransportRoutes();
      final vehicles = await client.getTransportVehicles();
      final items = await client.getInventoryItems();
      final buildings = await client.getHostelBuildings();
      if (!mounted) return;
      setState(() {
        _titles = titles;
        _loans = loans;
        _routes = routes;
        _vehicles = vehicles;
        _items = items;
        _buildings = buildings;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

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
    final safeTab = widget.initialTabIndex.clamp(0, 3);
    return ModuleTabs(
      length: 4,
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
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(icon: Icon(Icons.menu_book_outlined), text: 'Library'),
                Tab(icon: Icon(Icons.directions_bus_outlined), text: 'Transport'),
                Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Inventory'),
                Tab(icon: Icon(Icons.bed_outlined), text: 'Hostel'),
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
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addTitleDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Book Title')),
                      ),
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
                                title: Text('Due: ${l['dueDate']} • Status: ${l['status']}'),
                                trailing: l['returnedAtUtc'] == null
                                    ? OutlinedButton(
                                        onPressed: () async {
                                          if (_isLive) {
                                            await ref.read(appSessionProvider.notifier).client!.returnLibraryLoan(l['id'].toString(), {'finePerDay': 5});
                                            await _load();
                                          }
                                        },
                                        child: const Text('Return'),
                                      )
                                    : const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Returned'),
                              ),
                            )),
                      ],
                    ],
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addRouteDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Route')),
                      ),
                      const SizedBox(height: 8),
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
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addItemDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Inventory Item')),
                      ),
                      const SizedBox(height: 8),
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
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _addBuildingDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Hostel Building')),
                      ),
                      const SizedBox(height: 8),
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
