import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/update_service.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/devices/devices_screen.dart';
import '../features/fiber_wifi/fiber_wifi_screen.dart';
import '../features/profiles/profiles_screen.dart';
import '../features/tools/tools_screen.dart';
import '../l10n/strings.dart';
import '../ui/widgets/common.dart';
import 'providers.dart';

final currentTabProvider = StateProvider<int>((ref) => 0);

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  static const _tabs = [
    DashboardScreen(),
    DevicesScreen(),
    FiberWifiScreen(),
    ToolsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_checkUpdateQuietly());
  }

  Future<void> _checkUpdateQuietly() async {
    try {
      final info = await UpdateService.checkForUpdate(force: false, kv: ref.read(kvProvider));
      if (info != null && mounted) {
        await showUpdateDialog(context, info);
      }
    } catch (_) {
      // Quiet check: ignore network/API errors when offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(currentTabProvider);

    return Scaffold(
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: OfflineBanner(
              onManageProfiles: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ProfilesScreen()),
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(index: index, children: _tabs),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => ref.read(currentTabProvider.notifier).state = i,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: const Icon(Icons.dashboard),
            label: context.t('nav.dashboard'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.devices_outlined),
            selectedIcon: const Icon(Icons.devices),
            label: context.t('nav.devices'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.wifi_outlined),
            selectedIcon: const Icon(Icons.wifi),
            label: context.t('nav.fiber'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.tune_outlined),
            selectedIcon: const Icon(Icons.tune),
            label: context.t('nav.tools'),
          ),
        ],
      ),
    );
  }
}
