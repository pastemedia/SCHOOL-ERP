import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

class CampusOpsScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;
  const CampusOpsScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<CampusOpsScreen> createState() => _CampusOpsScreenState();
}

class _CampusOpsScreenState extends ConsumerState<CampusOpsScreen> {
  String? _statusMsg;

  @override
  Widget build(BuildContext context) {
    final safeTab = widget.initialTabIndex.clamp(0, 3);
    return DefaultTabController(
      length: 4,
      initialIndex: safeTab,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Campus Operations', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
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
                    children: [
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.book_outlined, color: OmegaTheme.primaryNavy),
                          title: const Text('Manipuri Grammar • Barcode: BK-001'),
                          subtitle: const Text('Overdue fine policy: ₹5.00/day • Prevents double-issue'),
                          trailing: OutlinedButton(
                            onPressed: () => setState(() => _statusMsg = 'Library copy BK-001 issued / returned atomically.'),
                            child: const Text('Issue / Return'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    children: [
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.directions_bus, color: OmegaTheme.primaryNavy),
                          title: const Text('RT-1 • Lamphel Route • MN-01-DEMO-1'),
                          subtitle: const Text('Seat capacity strictly enforced • ₹800.00/month'),
                          trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Seats Available'),
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    children: [
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.inventory_outlined, color: OmegaTheme.primaryNavy),
                          title: const Text('NB-A4 • A4 Register'),
                          subtitle: const Text('On hand: 6.00 pcs • Immutable stock ledger (blocks negative stock)'),
                          trailing: InrMoneyText(amount: 85),
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    children: [
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.hotel_outlined, color: OmegaTheme.primaryNavy),
                          title: const Text('Kangla Boys Hostel • Room 101'),
                          subtitle: const Text('Bed capacity strictly enforced • ₹3,500.00/month'),
                          trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.degraded, label: '1 Bed Open'),
                        ),
                      ),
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
