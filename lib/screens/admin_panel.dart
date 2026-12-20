import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/vehicle_catalog.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/ride_service.dart';
import '../services/app_version_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'admin_fleet_map_screen.dart';
import 'notifications_screen.dart';
import 'rider_dashboard_screen.dart';

class AdminPanelScreen extends StatefulWidget {
  final int initialTabIndex;
  final String? initialRiderSearch;
  const AdminPanelScreen({
    super.key,
    this.initialTabIndex = 0,
    this.initialRiderSearch,
  });

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final AuthService _authService = AuthService();
  final RideService _rideService = RideService();

  // Cached persistent streams to prevent rebuild flicker and keyboard closing
  late final Stream<List<Map<String, dynamic>>> _ridersStream = _rideService.streamUsers(role: 'rider');
  late final Stream<List<Map<String, dynamic>>> _usersStream = _rideService.streamUsers();

  // Dedicated focus nodes for search inputs
  final FocusNode _riderSearchFocusNode = FocusNode();
  final FocusNode _passengerSearchFocusNode = FocusNode();

  // Configurable owner commission percentage (synced with Firestore app_settings/local_pricing)
  double _ownerCommissionPercent = 15.0;
  final TextEditingController _commissionController = TextEditingController(text: '15');
  StreamSubscription<Map<String, dynamic>>? _pricingSub;

  String _formatCommission(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  Future<void> _saveCommissionPercent(double value) async {
    final clamped = value.clamp(0.0, 100.0);
    setState(() {
      _ownerCommissionPercent = clamped;
      _commissionController.text = _formatCommission(clamped);
    });
    await _rideService.updateLocalPricing(commissionPercent: clamped);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Owner commission saved: ${_formatCommission(clamped)}%'),
          backgroundColor: Colors.green.shade700,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 6,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 5),
    );
    if (widget.initialRiderSearch != null && widget.initialRiderSearch!.trim().isNotEmpty) {
      _riderSearchController.text = widget.initialRiderSearch!.trim();
    }
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _pricingSub = _rideService.streamLocalPricing().listen((pricing) {
      final comm = (pricing['commissionPercent'] as num?)?.toDouble();
      if (comm != null && mounted && comm != _ownerCommissionPercent) {
        setState(() {
          _ownerCommissionPercent = comm;
          _commissionController.text = _formatCommission(comm);
        });
      }
    });
    NotificationService().startLiveNotificationListener('admin', isAdmin: true);
  }

  @override
  void dispose() {
    _pricingSub?.cancel();
    _commissionController.dispose();
    _tabController.dispose();
    _riderSearchController.dispose();
    _passengerSearchController.dispose();
    _riderSearchFocusNode.dispose();
    _passengerSearchFocusNode.dispose();
    NotificationService().stopLiveNotificationListener();
    super.dispose();
  }

  Future<void> _makeCall(String? phone) async {
    if (phone == null || phone.trim().isEmpty) return;
    final clean = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri.parse('tel:$clean');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Call error: $e');
    }
  }

  Future<void> _openWhatsApp(String? phone, String message) async {
    if (phone == null || phone.trim().isEmpty) return;
    final clean = phone.replaceAll(RegExp(r'[^\d]'), '');
    final url = 'https://wa.me/$clean?text=${Uri.encodeComponent(message)}';
    final uri = Uri.parse(url);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('WhatsApp error: $e');
    }
  }

  Future<void> _openMaps(dynamic lat, dynamic lng) async {
    if (lat == null || lng == null) return;
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Map launcher error: $e');
    }
  }

  static const List<({String title, String subtitle, IconData icon})> _navMeta = [
    (title: 'Dashboard & Revenue', subtitle: 'Executive metrics, revenue & recent rides', icon: Icons.analytics_outlined),
    (title: 'Riders & Approval', subtitle: 'Approve drivers, inspect GPS & manage fleet', icon: Icons.two_wheeler),
    (title: 'Passengers & Users', subtitle: 'Manage passenger accounts, roles & admin access', icon: Icons.people_outline),
    (title: 'Account Switches', subtitle: 'Review passenger ↔ driver switch requests', icon: Icons.swap_horiz_rounded),
    (title: 'Intercity Dispatch', subtitle: 'Set final fares, assign drivers & track city trips', icon: Icons.alt_route),
    (title: 'Pricing & Helpline', subtitle: 'Configure per-vehicle fares, routes & support', icon: Icons.tune),
  ];

  Widget _buildResponsiveCardList({
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
    EdgeInsets padding = const EdgeInsets.all(16),
    double spacing = 14,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 850) {
          return ListView.separated(
            padding: padding,
            itemCount: itemCount,
            separatorBuilder: (_, __) => SizedBox(height: spacing),
            itemBuilder: itemBuilder,
          );
        }

        const colGap = 16.0;
        final available = (constraints.maxWidth - padding.horizontal - colGap).clamp(300.0, 2000.0);
        final cardWidth = available / 2;
        return SingleChildScrollView(
          padding: padding,
          child: Wrap(
            spacing: colGap,
            runSpacing: spacing,
            children: List.generate(
              itemCount,
              (index) => SizedBox(
                width: cardWidth,
                child: itemBuilder(context, index),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildWebDesktopShell(BuildContext context) {
    final activeIdx = _tabController.index.clamp(0, 5);
    final activeMeta = _navMeta[activeIdx];
    final adminEmail = FirebaseAuth.instance.currentUser?.email ?? 'Admin';

    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F6),
      body: Row(
        children: [
          // Persistent Dark Web Sidebar
          Container(
            width: 264,
            color: const Color(0xFF111827),
            child: Column(
              children: [
                // Brand Header
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
                  ),
                  child: Row(
                    children: [
                      const Logo(size: 34),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ShanGo',
                              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                            ),
                            Container(
                              margin: const EdgeInsets.only(top: 3),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: C.yellow.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'WEB ADMIN CONSOLE',
                                style: TextStyle(color: C.yellow, fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.6),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Main Section Navigation
                Expanded(
                  child: StreamBuilder<List<Map<String, dynamic>>>(
                    stream: _authService.streamSwitchRequests(),
                    builder: (context, switchSnap) {
                      final pendingSwitchCount = switchSnap.data?.length ?? 0;
                      return ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                            child: Text(
                              'MANAGEMENT',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.45),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                          for (int i = 0; i < _navMeta.length; i++) ...[
                            _buildSidebarNavTile(
                              icon: _navMeta[i].icon,
                              label: _navMeta[i].title,
                              selected: activeIdx == i,
                              badgeCount: i == 3 ? pendingSwitchCount : 0,
                              onTap: () {
                                _tabController.animateTo(i);
                                setState(() {});
                              },
                            ),
                          ],
                          const SizedBox(height: 14),
                          Divider(color: Colors.white.withValues(alpha: 0.08)),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                            child: Text(
                              'LIVE OPERATIONS',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.45),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                          _buildSidebarNavTile(
                            icon: Icons.radar_rounded,
                            label: 'Live Fleet Radar Map',
                            selected: false,
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const AdminFleetMapScreen()),
                              );
                            },
                          ),
                          StreamBuilder<int>(
                            stream: NotificationService().streamAdminUnreadCount(),
                            builder: (context, notifSnap) {
                              return _buildSidebarNavTile(
                                icon: Icons.notifications_outlined,
                                label: 'Notifications',
                                selected: false,
                                badgeCount: notifSnap.data ?? 0,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (_) => const NotificationsScreen(isAdminView: true)),
                                  );
                                },
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),

                // Admin Footer & Sign Out
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 17,
                        backgroundColor: C.yellow,
                        child: Icon(Icons.admin_panel_settings, color: C.black, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Administrator', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                            Text(
                              adminEmail,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 10.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.logout_rounded, color: Colors.white70, size: 19),
                        tooltip: 'Sign Out',
                        onPressed: () => _authService.signOut(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Main Content Area
          Expanded(
            child: Column(
              children: [
                // Top Desktop Header Bar
                Container(
                  height: 66,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                  child: Row(
                    children: [
                      Icon(activeMeta.icon, color: C.black, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              activeMeta.title,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.black),
                            ),
                            Text(
                              activeMeta.subtitle,
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: C.black,
                          backgroundColor: C.yellow.withValues(alpha: 0.18),
                          side: const BorderSide(color: C.yellow),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.radar_rounded, size: 18),
                        label: const Text('Fleet Radar Map', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const AdminFleetMapScreen()),
                          );
                        },
                      ),
                      const SizedBox(width: 10),
                      StreamBuilder<int>(
                        stream: NotificationService().streamAdminUnreadCount(),
                        builder: (context, notifSnap) {
                          final unread = notifSnap.data ?? 0;
                          return IconButton(
                            icon: Badge(
                              isLabelVisible: unread > 0,
                              label: Text('$unread', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                              backgroundColor: Colors.red,
                              child: const Icon(Icons.notifications_outlined, size: 24, color: C.black),
                            ),
                            tooltip: 'Admin Notifications',
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const NotificationsScreen(isAdminView: true)),
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // Centered Desktop Workspace
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1400),
                      child: IndexedStack(
                        index: activeIdx,
                        children: [
                          _buildDashboardTab(),
                          _buildRidersTab(),
                          _buildPassengersTab(),
                          _buildAccountSwitchesTab(),
                          _buildIntercityDispatchTab(),
                          _buildRoutesAndPricingTab(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarNavTile({
    required IconData icon,
    required String label,
    required bool selected,
    int badgeCount = 0,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: selected ? C.yellow : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(
          icon,
          size: 20,
          color: selected ? C.black : Colors.white70,
        ),
        title: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? C.black : Colors.white.withValues(alpha: 0.88),
          ),
        ),
        trailing: badgeCount > 0
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badgeCount',
                  style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
              )
            : null,
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).size.width >= 900) {
      return _buildWebDesktopShell(context);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        } else {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const AdminFleetMapScreen()),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: (kIsWeb && !Navigator.canPop(context))
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back to Fleet Map',
                  onPressed: () {
                    if (Navigator.canPop(context)) {
                      Navigator.pop(context);
                    } else {
                      Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminFleetMapScreen()),
                      );
                    }
                  },
                ),
          title: const Text('ShanGo Admin Console', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          actions: [
            IconButton(
              icon: const Icon(Icons.radar_rounded, color: C.black),
              tooltip: 'Fleet Radar Map',
              onPressed: () {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminFleetMapScreen()),
                );
              },
            ),
            StreamBuilder<int>(
              stream: NotificationService().streamAdminUnreadCount(),
              builder: (context, notifSnap) {
                final unread = notifSnap.data ?? 0;
                return IconButton(
                  icon: Badge(
                    isLabelVisible: unread > 0,
                    label: Text('$unread', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                    backgroundColor: Colors.red,
                    child: const Icon(Icons.notifications_outlined, size: 24),
                  ),
                  tooltip: 'Admin Notifications',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(isAdminView: true),
                      ),
                    );
                  },
                );
              },
            ),
            if (kIsWeb)
              IconButton(
                icon: const Icon(Icons.logout, color: C.black),
                tooltip: 'Sign Out',
                onPressed: () async {
                  await _authService.signOut();
                },
              ),
            const SizedBox(width: 8),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(48),
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _authService.streamSwitchRequests(),
              builder: (context, switchSnap) {
                final pendingSwitchCount = switchSnap.data?.length ?? 0;
                return TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  labelColor: C.black,
                  indicatorColor: C.yellow,
                  indicatorWeight: 4,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  tabs: [
                    const Tab(icon: Icon(Icons.analytics_outlined), text: 'Dashboard & Revenue'),
                    const Tab(icon: Icon(Icons.two_wheeler), text: 'Riders & Approval'),
                    const Tab(icon: Icon(Icons.people_outline), text: 'Passengers'),
                    Tab(
                      icon: Badge(
                        isLabelVisible: pendingSwitchCount > 0,
                        label: Text('$pendingSwitchCount'),
                        backgroundColor: Colors.red,
                        child: const Icon(Icons.swap_horiz_rounded),
                      ),
                      text: pendingSwitchCount > 0 ? 'Switches ($pendingSwitchCount)' : 'Account Switches',
                    ),
                    const Tab(icon: Icon(Icons.alt_route), text: 'Intercity Dispatch'),
                    const Tab(icon: Icon(Icons.tune), text: 'Pricing & Helpline'),
                  ],
                );
              },
            ),
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildDashboardTab(),
            _buildRidersTab(),
            _buildPassengersTab(),
            _buildAccountSwitchesTab(),
            _buildIntercityDispatchTab(),
            _buildRoutesAndPricingTab(),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // TAB 1: EXECUTIVE DASHBOARD & REVENUE SUMMARY
  // ==========================================
  Widget _buildDashboardTab() {
    return StreamBuilder<List<RideModel>>(
      stream: _rideService.streamAllRides(),
      builder: (context, ridesSnap) {
        return StreamBuilder<List<Map<String, dynamic>>>(
          stream: _rideService.streamUsers(),
          builder: (context, usersSnap) {
            return StreamBuilder<List<Map<String, dynamic>>>(
              stream: _rideService.streamAllIntercityBookings(),
              builder: (context, intercitySnap) {
                if (ridesSnap.connectionState == ConnectionState.waiting &&
                    usersSnap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: C.yellow));
                }

                final allRides = ridesSnap.data ?? [];
                final allUsers = usersSnap.data ?? [];
                final allIntercity = intercitySnap.data ?? [];

                final riders = allUsers.where((u) => u['role'] == 'rider').toList();
                final passengers = allUsers.where((u) => u['role'] != 'rider').toList();

                final pendingRiders = riders.where((r) => r['isApproved'] != true).toList();
                final approvedRiders = riders.where((r) => r['isApproved'] == true && r['isSuspended'] != true).toList();
                final suspendedRiders = riders.where((r) => r['isSuspended'] == true).toList();
                final pendingSwitches = allUsers.where((u) {
                  final req = u['switchRequest'] as Map<String, dynamic>?;
                  return req != null && req['status'] == 'pending';
                }).toList();

                final completedLocalRides = allRides.where((r) => r.status == 'completed').toList();
                final completedIntercityRides = allIntercity.where((b) => b['status'] == 'completed').toList();

                double totalLocalGross = 0.0;
                for (final r in completedLocalRides) {
                  totalLocalGross += r.estimatedFare;
                }

                double totalIntercityGross = 0.0;
                for (final b in completedIntercityRides) {
                  totalIntercityGross += ((b['fare'] as num?)?.toDouble() ?? 0.0);
                }

                final double totalGrossVolume = totalLocalGross + totalIntercityGross;
                final double ownerCommissionAmount = totalGrossVolume * (_ownerCommissionPercent / 100);
                final double driverNetPayouts = totalGrossVolume - ownerCommissionAmount;

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Revenue Banner
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: C.black,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4))],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Total Owner Revenue',
                                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(color: C.yellow, borderRadius: BorderRadius.circular(8)),
                                  child: Text(
                                    '${_formatCommission(_ownerCommissionPercent)}% Commission',
                                    style: const TextStyle(color: C.black, fontWeight: FontWeight.w900, fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'PKR ${ownerCommissionAmount.toStringAsFixed(0)}',
                              style: const TextStyle(color: C.yellow, fontSize: 32, fontWeight: FontWeight.w900),
                            ),
                            const Divider(color: Colors.white24, height: 24),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Gross Ride Volume', style: TextStyle(color: Colors.white60, fontSize: 11)),
                                    Text('PKR ${totalGrossVolume.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    const Text('Driver Net Payouts', style: TextStyle(color: Colors.white60, fontSize: 11)),
                                    Text('PKR ${driverNetPayouts.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Commission Adjuster (Presets + Manual % Input, Persisted to Firestore)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: C.grey,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.black12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Owner Commission:',
                                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                ),
                                SizedBox(
                                  width: 88,
                                  child: TextField(
                                    controller: _commissionController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                    decoration: InputDecoration(
                                      suffixText: '%',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: const BorderSide(color: Colors.black26),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed: () {
                                    final parsed = double.tryParse(_commissionController.text.trim());
                                    if (parsed == null || parsed < 0 || parsed > 100) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Enter a valid commission between 0 and 100%'),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                      return;
                                    }
                                    _saveCommissionPercent(parsed);
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: C.black,
                                    foregroundColor: C.yellow,
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [0.0, 5.0, 10.0, 12.0, 15.0, 20.0, 25.0].map((preset) {
                                final isSelected = (_ownerCommissionPercent - preset).abs() < 0.01;
                                return ChoiceChip(
                                  label: Text(
                                    '${preset.toInt()}%',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: isSelected ? C.black : Colors.black87,
                                    ),
                                  ),
                                  selected: isSelected,
                                  selectedColor: C.yellow,
                                  backgroundColor: Colors.white,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) => _saveCommissionPercent(preset),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      const Text('System Overview', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      const SizedBox(height: 12),

                      // Grid Cards
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 820;
                          return GridView.count(
                            crossAxisCount: isWide ? 4 : 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: isWide ? 1.85 : 1.4,
                            children: [
                          _buildStatCard(
                            title: 'Total Riders',
                            value: '${riders.length}',
                            subtitle: '${approvedRiders.length} Active • ${pendingRiders.length} Pending • ${suspendedRiders.length} Suspended',
                            icon: Icons.two_wheeler,
                            color: Colors.blue.shade700,
                          ),
                          _buildStatCard(
                            title: 'Total Passengers',
                            value: '${passengers.length}',
                            subtitle: 'Registered Customers',
                            icon: Icons.people,
                            color: Colors.green.shade700,
                          ),
                          _buildStatCard(
                            title: 'Completed Trips',
                            value: '${completedLocalRides.length + completedIntercityRides.length}',
                            subtitle: '${completedLocalRides.length} Local • ${completedIntercityRides.length} Intercity',
                            icon: Icons.check_circle,
                            color: Colors.amber.shade800,
                          ),
                          _buildStatCard(
                            title: 'Role Switch Requests',
                            value: '${pendingSwitches.length}',
                            subtitle: 'Pending admin approval',
                            icon: Icons.swap_horiz_rounded,
                            color: Colors.purple.shade700,
                          ),
                          _buildStatCard(
                            title: 'Pending Driver Signups',
                            value: '${pendingRiders.length}',
                            subtitle: 'New drivers awaiting review',
                            icon: Icons.pending_actions,
                            color: Colors.orange.shade800,
                          ),
                        ],
                      );
                        },
                      ),

                      const SizedBox(height: 24),
                      const Text('Recent Local Rides', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      const SizedBox(height: 10),

                      if (allRides.isEmpty)
                        const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('No ride records yet.')))
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: allRides.take(5).length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final r = allRides[i];
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(color: C.grey, borderRadius: BorderRadius.circular(12)),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: r.status == 'completed' ? Colors.green.shade100 : C.yellow,
                                    child: Icon(r.status == 'completed' ? Icons.check : Icons.directions_bike, color: C.black, size: 18),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${r.pickupAddress} ➔ ${r.dropAddress}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                        Text('Passenger: ${r.customerName} • Driver: ${r.riderName ?? "Unassigned"}', style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text('PKR ${r.estimatedFare.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                                      Text(r.status.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: r.status == 'completed' ? Colors.green.shade800 : Colors.black54)),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: Colors.grey.shade700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, color: color, size: 20),
            ],
          ),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
          Text(subtitle, style: TextStyle(fontSize: 10, color: Colors.grey.shade600), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 2: RIDERS APPROVAL & MANAGEMENT
  // ==========================================
  String _riderFilter = 'all'; // 'all', 'pending', 'approved', 'suspended'
  String _vehicleTypeFilter = 'all'; // 'all', 'bike', 'car', 'auto', 'other'
  final TextEditingController _riderSearchController = TextEditingController();
  String _riderSearchQuery = '';

  // Tab 3: Passengers & Users search & filters
  final TextEditingController _passengerSearchController = TextEditingController();
  String _passengerSearchQuery = '';
  String _passengerRoleFilter = 'passenger'; // 'passenger', 'all', 'rider', 'admin', 'suspended'

  bool _matchesVehicle(String? vehicleType, String filterKey) {
    if (filterKey == 'all') return true;
    return VehicleCatalog.normalizeKey(vehicleType) == filterKey;
  }

  IconData _getVehicleIcon(String? vehicleType) {
    return VehicleCatalog.iconFor(vehicleType);
  }

  String _formatAgo(dynamic ts) {
    if (ts is! Timestamp) return '';
    final diff = DateTime.now().difference(ts.toDate());
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Widget _buildRidersTab() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _ridersStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: C.yellow));
        }

        final allRiders = snapshot.data ?? [];

        final filteredRiders = allRiders.where((r) {
          final isApproved = r['isApproved'] == true;
          final isSuspended = r['isSuspended'] == true;
          final hasPendingVehicleReq = (r['vehicleChangeRequest'] as Map<String, dynamic>?)?['status'] == 'pending';
          final int walletBal = ((r['walletBalance'] as num?)?.toDouble() ?? 0.0).round();
          if (_riderFilter == 'pending' && (isApproved || isSuspended)) return false;
          if (_riderFilter == 'vehicle_change' && !hasPendingVehicleReq) return false;
          if (_riderFilter == 'has_balance' && walletBal <= 0) return false;
          if (_riderFilter == 'zero_balance' && walletBal > 0) return false;
          if (_riderFilter == 'approved' && (!isApproved || isSuspended)) return false;
          if (_riderFilter == 'suspended' && !isSuspended) return false;

          if (!_matchesVehicle(r['vehicleType'] as String?, _vehicleTypeFilter)) return false;

          if (_riderSearchQuery.isNotEmpty) {
            final name = (r['name'] as String? ?? '').toLowerCase();
            final phone = (r['phone'] as String? ?? '').toLowerCase();
            final plate = (r['vehiclePlate'] as String? ?? r['plateNumber'] as String? ?? r['vehicleNumber'] as String? ?? '').toLowerCase();
            final model = (r['vehicleModel'] as String? ?? '').toLowerCase();
            final cnic = (r['cnic'] as String? ?? r['cnicNumber'] as String? ?? '').toLowerCase();
            final email = (r['email'] as String? ?? '').toLowerCase();
            final city = (r['lastCity'] as String? ?? r['city'] as String? ?? '').toLowerCase();

            final q = _riderSearchQuery;
            final matches = name.contains(q) ||
                phone.contains(q) ||
                plate.contains(q) ||
                model.contains(q) ||
                cnic.contains(q) ||
                email.contains(q) ||
                city.contains(q);
            if (!matches) return false;
          }

          return true;
        }).toList();

        final int fundedCount = allRiders
            .where((r) => (((r['walletBalance'] as num?)?.toDouble() ?? 0.0).round()) > 0)
            .length;
        final int zeroBalanceCount = allRiders.length - fundedCount;
        final int totalFleetWallet = allRiders.fold<int>(
          0,
          (acc, r) {
            final b = ((r['walletBalance'] as num?)?.toDouble() ?? 0.0).round();
            return acc + (b > 0 ? b : 0);
          },
        );

        return Column(
          children: [
            // Filter & Search Bars Container
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Fleet Wallet Summary Strip
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _riderFilter = _riderFilter == 'has_balance' ? 'all' : 'has_balance'),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _riderFilter == 'has_balance' ? const Color(0xFF166534) : const Color(0xFFBBF7D0),
                                width: _riderFilter == 'has_balance' ? 1.8 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.account_balance_wallet_rounded, size: 18, color: Color(0xFF166534)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Has Balance: $fundedCount Drivers',
                                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF166534)),
                                      ),
                                      Text(
                                        'Total Fleet Wallet: PKR $totalFleetWallet',
                                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF15803D)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _riderFilter = _riderFilter == 'zero_balance' ? 'all' : 'zero_balance'),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _riderFilter == 'zero_balance' ? Colors.red.shade700 : const Color(0xFFFECACA),
                                width: _riderFilter == 'zero_balance' ? 1.8 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.money_off_csred_rounded, size: 18, color: Colors.red.shade700),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Zero Balance: $zeroBalanceCount Drivers',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Colors.red.shade900),
                                      ),
                                      Text(
                                        'PKR 0 • Blocked from rides',
                                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.red.shade700),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Search Bar for Drivers
                  Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _riderSearchQuery.isNotEmpty ? C.black : const Color(0xFFE5E7EB),
                        width: _riderSearchQuery.isNotEmpty ? 1.5 : 1,
                      ),
                    ),
                    child: TextField(
                      controller: _riderSearchController,
                      focusNode: _riderSearchFocusNode,
                      onChanged: (val) => setState(() => _riderSearchQuery = val.trim().toLowerCase()),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        hintText: 'Search rider by name, phone, plate, CNIC...',
                        hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade500, fontWeight: FontWeight.normal),
                        prefixIcon: const Icon(Icons.search, color: Colors.black54, size: 20),
                        suffixIcon: _riderSearchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18, color: Colors.black54),
                                onPressed: () {
                                  _riderSearchController.clear();
                                  setState(() => _riderSearchQuery = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Row 1: Status Filter
                  Row(
                    children: [
                      const Text(
                        'STATUS:',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.black54, letterSpacing: 0.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip('All Drivers (${allRiders.length})', 'all', Icons.people_alt_rounded),
            const SizedBox(width: 8),
                        _buildFilterChip('Pending Approval (${allRiders.where((r) => r['isApproved'] != true && r['isSuspended'] != true).length})', 'pending', Icons.access_time_rounded),
            const SizedBox(width: 8),
                        _buildFilterChip(
                          'Vehicle Changes (${allRiders.where((r) => (r['vehicleChangeRequest'] as Map<String, dynamic>?)?['status'] == 'pending').length})',
                          'vehicle_change',
                          Icons.published_with_changes_rounded,
                        ),
            const SizedBox(width: 8),
                        _buildFilterChip(
                          'Has Balance ($fundedCount)',
                          'has_balance',
                          Icons.account_balance_wallet_rounded,
                        ),
            const SizedBox(width: 8),
                        _buildFilterChip(
                          'Zero Balance ($zeroBalanceCount)',
                          'zero_balance',
                          Icons.money_off_csred_rounded,
                        ),
            const SizedBox(width: 8),
                        _buildFilterChip('Approved (${allRiders.where((r) => r['isApproved'] == true && r['isSuspended'] != true).length})', 'approved', Icons.check_circle_rounded),
            const SizedBox(width: 8),
                        _buildFilterChip('Suspended (${allRiders.where((r) => r['isSuspended'] == true).length})', 'suspended', Icons.block_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Row 2: Vehicle Type Filter
                  Row(
                    children: [
                      const Text(
                        'VEHICLE TYPE:',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.black54, letterSpacing: 0.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildVehicleFilterChip('All Vehicles (${allRiders.length})', 'all', Icons.commute),
                        for (final v in VehicleCatalog.driverVehicleOptions) ...[
              const SizedBox(width: 8),
                          _buildVehicleFilterChip(
                            '${v.shortName} (${allRiders.where((r) => _matchesVehicle(r['vehicleType'] as String?, v.key)).length})',
                            v.key,
                            v.fallbackIcon,
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Search results banner
                  if (_riderSearchQuery.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFCD34D)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.search, size: 14, color: Color(0xFFB45309)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Found ${filteredRiders.length} matching rider${filteredRiders.length == 1 ? '' : 's'} for "$_riderSearchQuery"',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              _riderSearchController.clear();
                              setState(() => _riderSearchQuery = '');
                            },
                            child: const Text(
                              'Clear',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.red),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),

            Expanded(
              child: filteredRiders.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.filter_alt_off_outlined, size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            _riderSearchQuery.isNotEmpty
                                ? 'No riders matching "$_riderSearchQuery"'
                                : 'No drivers found with current filters.',
                            style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Status: ${_riderFilter.toUpperCase()} • Vehicle: ${_vehicleTypeFilter.toUpperCase()}',
                            style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                          ),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            icon: const Icon(Icons.refresh, size: 16),
                            label: Text(_riderSearchQuery.isNotEmpty ? 'Clear Search & Filters' : 'Reset Filters'),
                            onPressed: () => setState(() {
                              _riderSearchController.clear();
                              _riderSearchQuery = '';
                              _riderFilter = 'all';
                              _vehicleTypeFilter = 'all';
                            }),
                          ),
                        ],
                      ),
                    )
                  : _buildResponsiveCardList(
                      padding: const EdgeInsets.all(16),
                      itemCount: filteredRiders.length,
                      spacing: 14,
                      itemBuilder: (context, index) => _buildRiderCard(filteredRiders[index]),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterChip(String label, String key, [IconData? icon]) {
    final isSelected = _riderFilter == key;
    return ChoiceChip(
      avatar: icon != null ? Icon(icon, size: 16, color: isSelected ? C.black : Colors.black54) : null,
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
          color: isSelected ? C.black : Colors.black87,
        ),
      ),
      selected: isSelected,
      selectedColor: C.yellow,
      backgroundColor: Colors.grey.shade100,
      side: BorderSide(color: isSelected ? Colors.amber.shade700 : Colors.grey.shade300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (_) => setState(() => _riderFilter = key),
    );
  }

  Widget _buildVehicleFilterChip(String label, String key, IconData icon) {
    final isSelected = _vehicleTypeFilter == key;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: isSelected ? C.black : Colors.black54),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
          color: isSelected ? C.black : Colors.black87,
        ),
      ),
      selected: isSelected,
      selectedColor: C.yellow,
      backgroundColor: Colors.grey.shade100,
      side: BorderSide(color: isSelected ? Colors.amber.shade700 : Colors.grey.shade300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (_) => setState(() => _vehicleTypeFilter = key),
    );
  }

  Widget _buildRiderCard(Map<String, dynamic> rider) {
    final uid = rider['uid'] ?? '';
    final name = (rider['name'] ?? 'Driver').toString().trim();
    final phone = (rider['phone'] ?? 'No Phone').toString().trim();
    final email = (rider['email'] ?? '').toString().trim();
    final vehicleType = (rider['vehicleType'] ?? 'Bike').toString().trim();
    final vehicleModel = (rider['vehicleModel'] ?? '').toString().trim();
    final plateNumber = (rider['plateNumber'] ?? '').toString().trim();
    final rating = (rider['rating'] as num?)?.toDouble() ?? 5.0;
    final totalRatings = (rider['totalRatings'] as num?)?.toInt() ?? 1;
    final isApproved = rider['isApproved'] == true;
    final isSuspended = rider['isSuspended'] == true;
    final isDriverAdmin = rider['isAdmin'] == true || rider['role'] == 'admin';
    final bool isOnlineNow = rider['isOnlineNow'] == true;
    final double? lastLat = (rider['lastLat'] as num?)?.toDouble();
    final double? lastLng = (rider['lastLng'] as num?)?.toDouble();
    final bool hasGps = lastLat != null && lastLng != null && (lastLat != 0.0 || lastLng != 0.0);
    final String lastCity = (rider['lastCity'] as String?) ?? '';
    final String lastAddress = (rider['lastAddress'] as String?) ?? '';
    final String locAgo = _formatAgo(rider['lastLocationUpdatedAt']);
    final String displayVehicle = VehicleCatalog.displayNameFor(vehicleType);

    // Format vehicle summary: e.g. "Honda (FB3361) · Motorcycle"
    String vehicleSummary;
    if (vehicleModel.isNotEmpty && plateNumber.isNotEmpty) {
      vehicleSummary = '$vehicleModel ($plateNumber) · $displayVehicle';
    } else if (vehicleModel.isNotEmpty) {
      vehicleSummary = '$vehicleModel · $displayVehicle';
    } else if (plateNumber.isNotEmpty) {
      vehicleSummary = '$plateNumber · $displayVehicle';
    } else {
      vehicleSummary = displayVehicle;
    }

    Color badgeBg;
    Color badgeFg;
    String statusText;

    if (isSuspended) {
      badgeBg = const Color(0xFFFEE2E2);
      badgeFg = const Color(0xFF991B1B);
      statusText = 'SUSPENDED';
    } else if (isApproved) {
      badgeBg = const Color(0xFFDCFCE7);
      badgeFg = const Color(0xFF166534);
      statusText = 'APPROVED & ACTIVE';
    } else {
      badgeBg = const Color(0xFFFEF3C7);
      badgeFg = const Color(0xFFB45309);
      statusText = 'PENDING APPROVAL';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isSuspended
              ? const Color(0xFFFCA5A5)
              : (isApproved ? const Color(0xFFE5E7EB) : const Color(0xFFFCD34D)),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. TOP HEADER ROW (Avatar with status dot, Name & Contacts, Status Badge)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: C.black,
                    child: Icon(_getVehicleIcon(vehicleType), color: const Color(0xFFFFCC00), size: 28),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: isSuspended
                            ? const Color(0xFFEF4444)
                            : (isApproved ? const Color(0xFF22C55E) : const Color(0xFFF59E0B)),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5, color: Colors.black87),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isDriverAdmin)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFF59E0B)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.shield, size: 11, color: Color(0xFFB45309)),
                                SizedBox(width: 2),
                                Text('ADMIN', style: TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.w900, fontSize: 9)),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.phone, size: 13, color: Colors.black54),
                        const SizedBox(width: 5),
                        Text(phone, style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5, fontWeight: FontWeight.w500)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const Icon(Icons.mail_outline, size: 13, color: Colors.black54),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            email.isNotEmpty ? email : 'No email provided',
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeFg.withValues(alpha: 0.15)),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: badgeFg,
                    fontWeight: FontWeight.w800,
                    fontSize: 10,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 2. DASHBOARD LINK ROW
          InkWell(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RiderDashboardScreen(
                    riderId: uid,
                    initialRiderData: rider,
                    isAdminView: true,
                  ),
                ),
              );
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.bar_chart_rounded, size: 18, color: Color(0xFF0284C7)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Tap to view Driver Dashboard & all rides',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFF0284C7)),
                ],
              ),
            ),
          ),
          const Divider(height: 18, thickness: 0.8, color: Color(0xFFE5E7EB)),

          // 3. VEHICLE & PASSENGER RATING ROW
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Vehicle & Plate', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 3),
                    Text(
                      vehicleSummary,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Colors.black87),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Passenger Rating', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, color: Color(0xFFFBBF24), size: 18),
                      const SizedBox(width: 4),
                      Text(
                        '${rating.toStringAsFixed(1)} ($totalRatings reviews)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: Colors.black87),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),

          // 4. LIVE GPS LOCATION + SCHEDULED TRIPS TAG
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: hasGps ? const Color(0xFFEFF6FF) : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: hasGps ? const Color(0xFFBFDBFE) : const Color(0xFFE5E7EB)),
            ),
            child: Row(
              children: [
                Icon(
                  isOnlineNow ? Icons.my_location : (hasGps ? Icons.location_on : Icons.location_off_outlined),
                  size: 16,
                  color: isOnlineNow ? const Color(0xFF166534) : (hasGps ? const Color(0xFF1E40AF) : Colors.grey),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    hasGps
                        ? '${isOnlineNow ? "ONLINE" : "Last GPS"}: ${lastCity.isNotEmpty ? lastCity : "${lastLat.toStringAsFixed(3)}, ${lastLng.toStringAsFixed(3)}"}${lastAddress.isNotEmpty && !lastAddress.contains(lastCity) ? " ($lastAddress)" : ""}${locAgo.isNotEmpty ? " • $locAgo" : ""}'
                        : 'Current GPS not picked yet (driver offline / not opened app)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: hasGps ? const Color(0xFF1E3A8A) : Colors.grey.shade600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasGps) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => AdminFleetMapScreen(focusDriverUid: uid)),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: C.black,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: const Text(
                        'Map',
                        style: TextStyle(color: C.yellow, fontSize: 10.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: (rider['isAvailableForScheduled'] ?? true) ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (rider['isAvailableForScheduled'] ?? true) ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  (rider['isAvailableForScheduled'] ?? true) ? Icons.check_circle : Icons.pause_circle_filled,
                  size: 15,
                  color: (rider['isAvailableForScheduled'] ?? true) ? const Color(0xFF166534) : Colors.red.shade700,
                ),
                const SizedBox(width: 6),
                Text(
                  (rider['isAvailableForScheduled'] ?? true)
                      ? 'Scheduled Trips: Active / Available'
                      : 'Scheduled Trips: Paused by Driver',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: (rider['isAvailableForScheduled'] ?? true) ? const Color(0xFF166534) : Colors.red.shade800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final int walletBal = ((rider['walletBalance'] as num?)?.toDouble() ?? 0.0).round();
              final bool hasBal = walletBal > 0;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: hasBal ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hasBal ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_rounded,
                      size: 18,
                      color: hasBal ? const Color(0xFF166534) : Colors.red.shade700,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Wallet Balance: PKR $walletBal',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: hasBal ? const Color(0xFF166534) : Colors.red.shade900,
                            ),
                          ),
                          Text(
                            hasBal ? 'Active • Receives ride requests' : 'Zero balance • Blocked from local rides',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: hasBal ? const Color(0xFF15803D) : Colors.red.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: C.black,
                        foregroundColor: C.yellow,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      ),
                      icon: const Icon(Icons.edit_rounded, size: 14),
                      label: const Text('Manage Wallet', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                      onPressed: () => _showManageDriverWalletDialog(rider),
                    ),
                  ],
                ),
              );
            },
          ),
          if ((rider['vehicleChangeRequest'] as Map<String, dynamic>?)?['status'] == 'pending') ...[
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final vReq = rider['vehicleChangeRequest'] as Map<String, dynamic>;
                final reqType = VehicleCatalog.normalizeKey(vReq['requestedVehicleType']?.toString());
                final reqModel = (vReq['requestedVehicleModel'] ?? '').toString();
                final reqPlate = (vReq['requestedPlateNumber'] ?? '').toString();
                final reqInfo = VehicleCatalog.byKey(reqType);
                final summaryText = '${reqInfo.displayName} • $reqModel ($reqPlate)';

                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.amber.shade500, width: 1.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 30,
                            height: 30,
                            child: Image.asset(
                              reqInfo.imageAsset,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(reqInfo.fallbackIcon, size: 20, color: C.black),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Pending Vehicle Change Request',
                              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: Colors.amber.shade900),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'New Vehicle: $summaryText',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: C.black),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: const Icon(Icons.check_circle_outline, size: 16),
                              label: const Text('Approve Change', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                await _authService.approveVehicleChangeRequest(uid);
                                await NotificationService().notifyDriverVehicleChangeResult(
                                  driverUid: uid,
                                  approved: true,
                                  vehicleSummary: summaryText,
                                );
                                if (mounted) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text('Approved vehicle update for $name!'),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red.shade700,
                              side: BorderSide(color: Colors.red.shade300),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.close, size: 16),
                            label: const Text('Reject', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              await _authService.rejectVehicleChangeRequest(uid);
                              await NotificationService().notifyDriverVehicleChangeResult(
                                driverUid: uid,
                                approved: false,
                                vehicleSummary: summaryText,
                              );
                              if (mounted) {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text('Declined vehicle change request for $name.'),
                                    backgroundColor: Colors.orange.shade800,
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 14),

          // 5. ACTION BUTTONS ROW 1 (Driver Dashboard & Suspend/Approve)
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: C.black,
                    foregroundColor: const Color(0xFFFFCC00),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.grid_view_rounded, size: 17, color: Color(0xFFFFCC00)),
                  label: const Text(
                    'Driver Dashboard',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RiderDashboardScreen(
                          riderId: uid,
                          initialRiderData: rider,
                          isAdminView: true,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: isSuspended
                    ? ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Reactivate Account', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                        onPressed: () async {
                          await _authService.setUserSuspensionStatus(uid, isSuspended: false);
                          await _authService.setRiderApprovalStatus(uid, isApproved: true);
                          await NotificationService().notifyUserAccountSuspension(
                            uid: uid,
                            isSuspended: false,
                            role: 'rider',
                          );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name account reactivated!')));
                          }
                        },
                      )
                    : (!isApproved
                        ? ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              elevation: 0,
                            ),
                            icon: const Icon(Icons.check_circle, size: 17),
                            label: const Text('Approve Driver', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                            onPressed: () async {
                              await _authService.setRiderApprovalStatus(uid, isApproved: true);
                              await NotificationService().notifyDriverAccountApproved(
                                driverUid: uid,
                                driverName: name,
                              );
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name approved successfully!')));
                              }
                            },
                          )
                        : ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              elevation: 0,
                            ),
                            icon: const Icon(Icons.do_not_disturb_alt_rounded, size: 17),
                            label: const Text('Suspend Account', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                            onPressed: () async {
                              await _authService.setUserSuspensionStatus(uid, isSuspended: true, reason: 'Suspended by Admin');
                              await NotificationService().notifyUserAccountSuspension(
                                uid: uid,
                                isSuspended: true,
                                reason: 'Violation of driver policies or admin decision.',
                                role: 'rider',
                              );
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name account has been suspended.')));
                              }
                            },
                          )),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 6. ACTION BUTTONS ROW 2 (Make Admin, Reviews, Call, WhatsApp)
          Row(
            children: [
              // 1. Make Admin
              Expanded(
                flex: 4,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: isDriverAdmin ? const Color(0xFFD97706) : const Color(0xFF2563EB),
                    side: BorderSide(color: isDriverAdmin ? const Color(0xFFFCD34D) : const Color(0xFFE5E7EB), width: 1.2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
                  ),
                  icon: Icon(
                    isDriverAdmin ? Icons.remove_moderator : Icons.admin_panel_settings_rounded,
                    size: 16,
                    color: isDriverAdmin ? const Color(0xFFD97706) : const Color(0xFF2563EB),
                  ),
                  label: Text(
                    isDriverAdmin ? 'Revoke Admin' : 'Make Admin',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: isDriverAdmin ? const Color(0xFFD97706) : const Color(0xFF2563EB),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _toggleAdminStatus(uid, name, isDriverAdmin),
                ),
              ),
  const SizedBox(width: 8),

              // 2. Reviews
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    side: const BorderSide(color: Color(0xFFE5E7EB), width: 1.2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
                  ),
                  icon: const Icon(Icons.rate_review_outlined, size: 16, color: Colors.black87),
                  label: const Text(
                    'Reviews',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Colors.black87),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _showDriverReviewsDialog(uid, name),
                ),
              ),
  const SizedBox(width: 8),

              // 3. Phone Call Button
              Container(
                width: 44,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB), width: 1.2),
                ),
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.call, color: Colors.black87, size: 18),
                  tooltip: 'Call Driver',
                  onPressed: () => _makeCall(phone),
                ),
              ),
  const SizedBox(width: 8),

              // 4. WhatsApp Button
              Container(
                width: 44,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB), width: 1.2),
                ),
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF22C55E), size: 18),
                  tooltip: 'WhatsApp Driver',
                  onPressed: () => _openWhatsApp(phone, 'Hello $name, message from ShanGo Admin Console.'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _toggleAdminStatus(String uid, String name, bool currentIsAdmin) async {
    final newStatus = !currentIsAdmin;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(newStatus ? 'Promote to Admin?' : 'Revoke Admin Privileges?'),
        content: Text(
          newStatus
              ? 'Are you sure you want to make $name an Admin? They will be able to access the Admin Console, manage rides & pricing, and receive admin dispatch push notifications.'
              : 'Are you sure you want to remove Admin privileges for $name?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: newStatus ? Colors.indigo : Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(newStatus ? 'Make Admin' : 'Revoke Admin'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _authService.setUserAdminStatus(uid, isAdmin: newStatus);
      await NotificationService().notifyUserAdminStatusChanged(
        uid: uid,
        isAdmin: newStatus,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(newStatus ? '$name is now an Admin!' : 'Admin access revoked for $name.'),
            backgroundColor: newStatus ? Colors.green : Colors.black87,
          ),
        );
      }
    }
  }

  void _showDriverReviewsDialog(String riderId, String riderName) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.85,
        minChildSize: 0.4,
        expand: false,
        builder: (_, scrollController) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Passenger Reviews for $riderName', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              const Divider(height: 16),
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _rideService.streamRiderReviews(riderId),
                  builder: (context, snapshot) {
                    final reviews = snapshot.data ?? [];
                    if (reviews.isEmpty) {
                      return const Center(child: Text('No passenger reviews yet for this driver.'));
                    }
                    return ListView.separated(
                      controller: scrollController,
                      itemCount: reviews.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, i) {
                        final r = reviews[i];
                        final customerName = r['customerName'] ?? 'Passenger';
                        final rating = (r['rating'] as num?)?.toDouble() ?? 5.0;
                        final message = r['message'] ?? '';
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(backgroundColor: C.yellow, child: Icon(Icons.person, color: C.black)),
                          title: Text(customerName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: message.isNotEmpty ? Text('"$message"', style: const TextStyle(fontStyle: FontStyle.italic)) : null,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star, color: Colors.amber, size: 16),
                              const SizedBox(width: 4),
                              Text(rating.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.bold)),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // TAB 3: PASSENGER MANAGEMENT
  // ==========================================
  Widget _buildPassengersTab() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _usersStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: C.yellow));
        }

        final allUsers = snapshot.data ?? [];
        final passengerCount = allUsers.where((u) => u['role'] != 'rider').length;
        final riderCount = allUsers.where((u) => u['role'] == 'rider').length;
        final adminCount = allUsers.where((u) => u['isAdmin'] == true || u['role'] == 'admin').length;
        final suspendedCount = allUsers.where((u) => u['isSuspended'] == true).length;

        final filteredUsers = allUsers.where((u) {
          final isRider = u['role'] == 'rider';
          final isAdmin = u['isAdmin'] == true || u['role'] == 'admin';
          final isSuspended = u['isSuspended'] == true;

          if (_passengerRoleFilter == 'passenger' && isRider) return false;
          if (_passengerRoleFilter == 'rider' && !isRider) return false;
          if (_passengerRoleFilter == 'admin' && !isAdmin) return false;
          if (_passengerRoleFilter == 'suspended' && !isSuspended) return false;

          if (_passengerSearchQuery.isNotEmpty) {
            final name = (u['name'] as String? ?? '').toLowerCase();
            final phone = (u['phone'] as String? ?? '').toLowerCase();
            final email = (u['email'] as String? ?? '').toLowerCase();
            final cnic = (u['cnic'] as String? ?? u['cnicNumber'] as String? ?? '').toLowerCase();
            final plate = (u['vehiclePlate'] as String? ?? u['plateNumber'] as String? ?? u['vehicleNumber'] as String? ?? '').toLowerCase();
            final model = (u['vehicleModel'] as String? ?? '').toLowerCase();
            final city = (u['city'] as String? ?? '').toLowerCase();
            final role = (u['role'] as String? ?? 'passenger').toLowerCase();

            final q = _passengerSearchQuery;
            final matches = name.contains(q) ||
                phone.contains(q) ||
                email.contains(q) ||
                cnic.contains(q) ||
                plate.contains(q) ||
                model.contains(q) ||
                city.contains(q) ||
                role.contains(q);
            if (!matches) return false;
          }

          return true;
        }).toList();

        return Column(
          children: [
            // Filter & Search Header Container
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Search Bar for Passengers & Riders
                  Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _passengerSearchQuery.isNotEmpty ? C.black : const Color(0xFFE5E7EB),
                        width: _passengerSearchQuery.isNotEmpty ? 1.5 : 1,
                      ),
                    ),
                    child: TextField(
                      controller: _passengerSearchController,
                      focusNode: _passengerSearchFocusNode,
                      onChanged: (val) => setState(() => _passengerSearchQuery = val.trim().toLowerCase()),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        hintText: 'Search passenger or rider by name, phone, plate...',
                        hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade500, fontWeight: FontWeight.normal),
                        prefixIcon: const Icon(Icons.search, color: Colors.black54, size: 20),
                        suffixIcon: _passengerSearchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18, color: Colors.black54),
                                onPressed: () {
                                  _passengerSearchController.clear();
                                  setState(() => _passengerSearchQuery = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Filter Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildPassengerFilterChip('Passengers ($passengerCount)', 'passenger', Icons.people_outline),
            const SizedBox(width: 8),
                        _buildPassengerFilterChip('All Users (${allUsers.length})', 'all', Icons.groups_outlined),
            const SizedBox(width: 8),
                        _buildPassengerFilterChip('Riders ($riderCount)', 'rider', Icons.two_wheeler),
            const SizedBox(width: 8),
                        _buildPassengerFilterChip('Admins ($adminCount)', 'admin', Icons.shield_outlined),
            const SizedBox(width: 8),
                        _buildPassengerFilterChip('Suspended ($suspendedCount)', 'suspended', Icons.block_rounded),
                      ],
                    ),
                  ),

                  // Search results banner
                  if (_passengerSearchQuery.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFCD34D)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.search, size: 14, color: Color(0xFFB45309)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Found ${filteredUsers.length} matching user${filteredUsers.length == 1 ? '' : 's'} for "$_passengerSearchQuery"',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              _passengerSearchController.clear();
                              setState(() => _passengerSearchQuery = '');
                            },
                            child: const Text(
                              'Clear',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.red),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),

            Expanded(
              child: filteredUsers.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.person_search_outlined, size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            _passengerSearchQuery.isNotEmpty
                                ? 'No users matching "$_passengerSearchQuery"'
                                : 'No users found in this category.',
                            style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Category: ${_passengerRoleFilter.toUpperCase()}',
                            style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                          ),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            icon: const Icon(Icons.refresh, size: 16),
                            label: Text(_passengerSearchQuery.isNotEmpty ? 'Clear Search & Filters' : 'Reset Category'),
                            onPressed: () => setState(() {
                              _passengerSearchController.clear();
                              _passengerSearchQuery = '';
                              _passengerRoleFilter = 'passenger';
                            }),
                          ),
                        ],
                      ),
                    )
                  : _buildResponsiveCardList(
                      padding: const EdgeInsets.all(16),
                      itemCount: filteredUsers.length,
                      spacing: 12,
                      itemBuilder: (context, index) {
                        final p = filteredUsers[index];
                        final uid = p['uid'] ?? '';
                        final name = p['name'] ?? 'User';
                        final phone = p['phone'] ?? 'No Phone';
                        final email = p['email'] ?? '';
                        final isRider = p['role'] == 'rider';
                        final isSuspended = p['isSuspended'] == true;
                        final isPassengerAdmin = p['isAdmin'] == true || p['role'] == 'admin';
                        final vehiclePlate = p['vehiclePlate'] ?? p['plateNumber'] ?? p['vehicleNumber'];
                        final vehicleModel = p['vehicleModel'] ?? (isRider ? 'Motorbike' : null);

                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: isSuspended ? Colors.red.shade300 : Colors.grey.shade200),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2))],
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: isRider ? const Color(0xFFFEF3C7) : C.yellow,
                                child: Icon(
                                  isRider ? Icons.two_wheeler : Icons.person,
                                  color: isRider ? const Color(0xFFB45309) : C.black,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            name,
                                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        // Role badge
                                        Container(
                                          margin: const EdgeInsets.only(left: 6),
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: isRider ? const Color(0xFFE0E7FF) : const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: isRider ? const Color(0xFFA5B4FC) : const Color(0xFFCBD5E1)),
                                          ),
                                          child: Text(
                                            isRider ? 'RIDER' : 'PASSENGER',
                                            style: TextStyle(
                                              color: isRider ? const Color(0xFF4338CA) : Colors.blueGrey.shade800,
                                              fontWeight: FontWeight.w900,
                                              fontSize: 9,
                                            ),
                                          ),
                                        ),
                                        if (isPassengerAdmin)
                                          Container(
                                            margin: const EdgeInsets.only(left: 4),
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: const Color(0xFFF59E0B)),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.shield, size: 10, color: Color(0xFFB45309)),
                                                SizedBox(width: 2),
                                                Text('ADMIN', style: TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.w900, fontSize: 9)),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text('$phone • $email', style: TextStyle(color: Colors.grey.shade600, fontSize: 11.5)),
                                    if (isRider && (vehiclePlate != null || vehicleModel != null))
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          '${vehicleModel ?? 'Vehicle'} • ${vehiclePlate ?? ''}',
                                          style: const TextStyle(color: Colors.black87, fontSize: 11, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    if (isSuspended)
                                      Container(
                                        margin: const EdgeInsets.only(top: 4),
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(color: Colors.red.shade100, borderRadius: BorderRadius.circular(6)),
                                        child: const Text('ACCOUNT SUSPENDED', style: TextStyle(color: Colors.red, fontSize: 9, fontWeight: FontWeight.bold)),
                                      ),
                                  ],
                                ),
                              ),
                              if (isRider)
                                IconButton(
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.all(6),
                                  icon: const Icon(Icons.dashboard_outlined, size: 20, color: Colors.indigo),
                                  tooltip: 'Open Driver Dashboard',
                                  onPressed: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => RiderDashboardScreen(
                                          riderId: uid,
                                          initialRiderData: p,
                                          isAdminView: true,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(6),
                                icon: const Icon(Icons.call, size: 20),
                                tooltip: isRider ? 'Call Rider' : 'Call Passenger',
                                onPressed: () => _makeCall(phone),
                              ),
                              const SizedBox(width: 2),
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(6),
                                icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                                tooltip: 'WhatsApp',
                                onPressed: () => _openWhatsApp(phone, 'Hello $name, message from ShanGo Admin.'),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (val) async {
                                  if (val == 'dashboard') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => RiderDashboardScreen(
                                          riderId: uid,
                                          initialRiderData: p,
                                          isAdminView: true,
                                        ),
                                      ),
                                    );
                                  } else if (val == 'suspend') {
                                    await _authService.setUserSuspensionStatus(uid, isSuspended: true);
                                    await NotificationService().notifyUserAccountSuspension(
                                      uid: uid,
                                      isSuspended: true,
                                      role: isRider ? 'rider' : 'customer',
                                    );
                                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name suspended.')));
                                  } else if (val == 'unsuspend') {
                                    await _authService.setUserSuspensionStatus(uid, isSuspended: false);
                                    await NotificationService().notifyUserAccountSuspension(
                                      uid: uid,
                                      isSuspended: false,
                                      role: isRider ? 'rider' : 'customer',
                                    );
                                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name unsuspended.')));
                                  } else if (val == 'toggle_admin') {
                                    await _toggleAdminStatus(uid, name, isPassengerAdmin);
                                  }
                                },
                                itemBuilder: (_) => [
                                  if (isRider)
                                    const PopupMenuItem(
                                      value: 'dashboard',
                                      child: Row(
                                        children: [
                                          Icon(Icons.dashboard_customize_outlined, size: 18, color: Colors.indigo),
                                          SizedBox(width: 8),
                                          Text('Driver Dashboard'),
                                        ],
                                      ),
                                    ),
                                  PopupMenuItem(
                                    value: 'toggle_admin',
                                    child: Row(
                                      children: [
                                        Icon(
                                          isPassengerAdmin ? Icons.remove_moderator : Icons.admin_panel_settings,
                                          size: 18,
                                          color: isPassengerAdmin ? Colors.orange.shade800 : Colors.indigo.shade700,
                                        ),
                                        SizedBox(width: 8),
                                        Text(isPassengerAdmin ? 'Revoke Admin' : 'Make Admin'),
                                      ],
                                    ),
                                  ),
                                  if (!isSuspended)
                                    const PopupMenuItem(value: 'suspend', child: Text('Suspend Account', style: TextStyle(color: Colors.red)))
                                  else
                                    const PopupMenuItem(value: 'unsuspend', child: Text('Unsuspend Account', style: TextStyle(color: Colors.green))),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPassengerFilterChip(String label, String key, IconData icon) {
    final isSelected = _passengerRoleFilter == key;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: isSelected ? C.black : Colors.black54),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
          color: isSelected ? C.black : Colors.black87,
        ),
      ),
      selected: isSelected,
      selectedColor: C.yellow,
      backgroundColor: Colors.grey.shade100,
      side: BorderSide(color: isSelected ? Colors.amber.shade700 : Colors.grey.shade300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (_) => setState(() => _passengerRoleFilter = key),
    );
  }

  // ==========================================
  // TAB 4: ACCOUNT SWITCH REQUESTS & APPROVAL
  // ==========================================
  Widget _buildAccountSwitchesTab() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _authService.streamSwitchRequests(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: C.yellow));
        }

        final requests = snapshot.data ?? [];
        if (requests.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.check_circle_outline, size: 56, color: Colors.green.shade600),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No Pending Account Switch Requests',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'When a user requests to switch their account type (Passenger ⇄ Driver), their application will appear here for verification and approval.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13, height: 1.4),
                  ),
                ],
              ),
            ),
          );
        }

        return _buildResponsiveCardList(
          padding: const EdgeInsets.all(16),
          itemCount: requests.length,
          spacing: 14,
          itemBuilder: (context, index) => _buildSwitchRequestCard(requests[index]),
        );
      },
    );
  }

  Widget _buildSwitchRequestCard(Map<String, dynamic> user) {
    final uid = user['uid'] ?? '';
    final name = user['name'] ?? 'User';
    final email = user['email'] ?? '';
    final phone = user['phone'] ?? (user['switchRequest']?['userPhone'] ?? 'No Phone');
    final req = (user['switchRequest'] as Map<String, dynamic>?) ?? {};
    final currentRole = req['currentRole'] ?? user['role'] ?? 'customer';
    final requestedRole = req['requestedRole'] ?? 'rider';
    final vehicleType = req['vehicleType'] ?? user['vehicleType'] ?? 'Bike';
    final vehicleModel = req['vehicleModel'] ?? user['vehicleModel'] ?? 'N/A';
    final plateNumber = req['plateNumber'] ?? user['plateNumber'] ?? 'N/A';
    final reason = req['reason'] as String?;

    final isTargetDriver = requestedRole == 'rider';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.shade300, width: 1.2),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: isTargetDriver ? C.black : C.yellow,
                child: Icon(
                  isTargetDriver ? Icons.two_wheeler : Icons.person,
                  color: isTargetDriver ? C.yellow : C.black,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('$phone • $email', style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3CD),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade400),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.hourglass_top, size: 12, color: Color(0xFF856404)),
                    SizedBox(width: 4),
                    Text(
                      'PENDING',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF856404)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Role Switch Flow Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FA),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Column(
                  children: [
                    const Text('Current Role', style: TextStyle(fontSize: 10, color: Colors.black54, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                      currentRole == 'rider' ? 'Driver / Rider' : 'Passenger',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Colors.black87),
                    ),
                  ],
                ),
                const Icon(Icons.arrow_forward_rounded, color: C.black, size: 20),
                Column(
                  children: [
                    const Text('Requested Role', style: TextStyle(fontSize: 10, color: Colors.black54, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                      requestedRole == 'rider' ? 'Driver / Rider' : 'Passenger',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.blue.shade800),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // If applying to be Driver, display vehicle info
          if (isTargetDriver) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Vehicle Application Details:', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.electric_moped_outlined, size: 16, color: Colors.black54),
                      const SizedBox(width: 6),
                      Text('Vehicle: $vehicleType ($vehicleModel)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.badge_outlined, size: 16, color: Colors.black54),
                      const SizedBox(width: 6),
                      Text('Number Plate: $plateNumber', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
            ),
          ],

          if (reason != null && reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Note: "$reason"', style: TextStyle(fontStyle: FontStyle.italic, color: Colors.grey.shade700, fontSize: 12)),
          ],

          const SizedBox(height: 14),

          // Action Buttons
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const Text('Approve Switch', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  onPressed: () async {
                    await _authService.approveAccountSwitchRequest(uid);
                    await NotificationService().notifyUserSwitchApproved(
                      uid: uid,
                      newRole: requestedRole,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Approved switch for $name to ${requestedRole == 'rider' ? 'Driver' : 'Passenger'}!'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade300),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text('Reject', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  onPressed: () => _showRejectSwitchDialog(uid, name),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: const Icon(Icons.call, size: 20),
                tooltip: 'Call Applicant',
                onPressed: () => _makeCall(phone),
              ),
              IconButton(
                icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                tooltip: 'WhatsApp Applicant',
                onPressed: () => _openWhatsApp(phone, 'Hello $name, regarding your ShanGo account switch request.'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showRejectSwitchDialog(String uid, String name) {
    final reasonController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Reject Switch for $name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter reason for declining the account switch:'),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(
                hintText: 'e.g. Invalid vehicle documents or plate number',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(ctx);
              await _authService.rejectAccountSwitchRequest(uid, reason: reasonController.text.trim());
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Account switch declined for $name.')),
                );
              }
            },
            child: const Text('Confirm Reject'),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 5: INTERCITY DISPATCH & DRIVER LINKING
  // ==========================================
  String _intercityFilter = 'all'; // 'all', 'unassigned', 'confirmed', 'completed'

  Widget _buildIntercityDispatchTab() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _rideService.streamAllIntercityBookings(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: C.yellow));
        }

        final allBookings = snapshot.data ?? [];
        if (allBookings.isEmpty) {
          return const Center(child: Text('No on-demand intercity requests found.'));
        }

        final unassignedCount = allBookings.where((b) => b['riderName'] == null && b['status'] != 'completed').length;
        final confirmedCount = allBookings.where((b) => b['riderName'] != null && b['status'] != 'completed').length;
        final completedCount = allBookings.where((b) => b['status'] == 'completed').length;

        final filteredBookings = allBookings.where((b) {
          if (_intercityFilter == 'unassigned') return b['riderName'] == null && b['status'] != 'completed';
          if (_intercityFilter == 'confirmed') return b['riderName'] != null && b['status'] != 'completed';
          if (_intercityFilter == 'completed') return b['status'] == 'completed';
          return true;
        }).toList();

        return Column(
          children: [
            // Filter Pills
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: Colors.white,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildIntercityFilterChip('All (${allBookings.length})', 'all'),
        const SizedBox(width: 8),
                    _buildIntercityFilterChip('Needs Driver ($unassignedCount)', 'unassigned'),
        const SizedBox(width: 8),
                    _buildIntercityFilterChip('Confirmed ($confirmedCount)', 'confirmed'),
        const SizedBox(width: 8),
                    _buildIntercityFilterChip('Completed ($completedCount)', 'completed'),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),

            Expanded(
              child: filteredBookings.isEmpty
                  ? Center(child: Text('No trips under $_intercityFilter category.'))
                  : _buildResponsiveCardList(
                      padding: const EdgeInsets.all(16),
                      itemCount: filteredBookings.length,
                      spacing: 16,
                      itemBuilder: (context, index) => _buildIntercityBookingCard(filteredBookings[index]),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildIntercityFilterChip(String label, String key) {
    final isSelected = _intercityFilter == key;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500, color: isSelected ? C.black : Colors.black87)),
      selected: isSelected,
      selectedColor: C.yellow,
      backgroundColor: C.grey,
      onSelected: (_) => setState(() => _intercityFilter = key),
    );
  }

  Widget _buildIntercityBookingCard(Map<String, dynamic> booking) {
    final id = booking['id'] ?? '';
    final from = booking['fromCity'] ?? 'Bannu';
    final to = booking['toCity'] ?? 'Peshawar';
    final customerName = booking['customerName'] ?? 'Passenger';
    final customerPhone = booking['customerPhone'] ?? '';
    final isRoundTrip = booking['isRoundTrip'] == true || booking['tripType'] == 'two_way';
    final vehicle = booking['vehicleType'] ?? 'Car';
    final vInfo = VehicleCatalog.byKey(vehicle.toString());
    final seatSelection = (booking['seatSelection'] ?? '').toString().trim();
    final fare = (booking['fare'] as num?)?.toInt() ?? 0;
    final bool fareConfirmed = booking['fareConfirmed'] == true && fare > 0;
    final standardFare = (booking['standardFare'] as num?)?.toInt() ?? 0;
    final scheduledDate = booking['scheduledDate'] ?? '';
    final scheduledTime = booking['scheduledTime'] ?? '';
    final returnDate = booking['returnDate'];
    final returnTime = booking['returnTime'];
    final status = booking['status'] ?? 'scheduled';
    final riderName = booking['riderName'];
    final riderPhone = booking['riderPhone'];
    final pickupAddress = booking['pickupAddress'] ?? '';
    final dropAddress = booking['dropAddress'] ?? '';
    final pickupCoordinates = booking['pickupCoordinates'] as Map<String, dynamic>?;
    final dropCoordinates = booking['dropCoordinates'] as Map<String, dynamic>?;
    final lastDeclinedBy = booking['lastDeclinedBy'] as String?;
    final lastDeclineReason = booking['lastDeclineReason'] as String?;

    final bool needsFinalFare = !fareConfirmed && fare <= 0;

    Color statusBg = Colors.amber.shade100;
    Color statusFg = Colors.amber.shade900;
    String statusLabel = 'SCHEDULED';

    if (status == 'completed') {
      statusBg = const Color(0xFFDBEAFE);
      statusFg = const Color(0xFF1E40AF);
      statusLabel = 'COMPLETED';
    } else if (status == 'cancelled') {
      statusBg = const Color(0xFFFEE2E2);
      statusFg = const Color(0xFF991B1B);
      statusLabel = 'CANCELLED';
    } else if (status == 'confirmed' || riderName != null) {
      statusBg = const Color(0xFFDCFCE7);
      statusFg = const Color(0xFF166534);
      statusLabel = 'CONFIRMED';
    } else if (needsFinalFare) {
      statusBg = const Color(0xFFFEF3C7);
      statusFg = const Color(0xFF92400E);
      statusLabel = 'SET FINAL FARE';
    } else if (riderName == null) {
      statusBg = const Color(0xFFFFEDD5);
      statusFg = const Color(0xFF9A3412);
      statusLabel = 'NEEDS DRIVER';
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: needsFinalFare
              ? Colors.amber.shade400
              : (riderName == null ? Colors.orange.shade300 : const Color(0xFFE5E7EB)),
          width: (needsFinalFare || riderName == null) ? 1.5 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. TOP HEADER: Route, Vehicle, RoundTrip badge, Status Badge, Agreed Fare
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '$from ➔ $to',
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: C.black),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                  const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isRoundTrip ? 'Round Trip' : 'One Way',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.black87),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: C.yellow, width: 1.3),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: Image.asset(
                                    vInfo.imageAsset,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => Icon(vInfo.fallbackIcon, size: 18, color: C.black),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    '${vInfo.displayName}${seatSelection.isNotEmpty ? " • $seatSelection" : ""}',
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: C.black),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.event, size: 14, color: Colors.black54),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  '$scheduledDate at $scheduledTime',
                                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5, fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          if (isRoundTrip && returnDate != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                '🔄 Return: $returnDate at ${returnTime ?? ""}',
                                style: TextStyle(color: Colors.green.shade800, fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(8)),
                          child: Text(
                            statusLabel,
                            style: TextStyle(color: statusFg, fontWeight: FontWeight.w900, fontSize: 10.5),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          fare > 0 ? 'PKR $fare' : 'Pending Fare',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: fare > 0 ? 16 : 12.5,
                            color: fare > 0 ? C.black : Colors.orange.shade900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Admin Final Fare Control Banner & Driver Decline Alert
          if (lastDeclinedBy != null && lastDeclinedBy.isNotEmpty && riderName == null) ...[
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.red, size: 18),
      const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Previous driver ($lastDeclinedBy) declined: ${lastDeclineReason ?? "Unavailable"}. Please reassign.',
                      style: TextStyle(fontSize: 11.5, color: Colors.red.shade900, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (needsFinalFare && status != 'completed' && status != 'cancelled') ...[
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Row(
                children: [
                  const Icon(Icons.payments_outlined, color: Color(0xFFD97706), size: 20),
      const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      standardFare > 0
                          ? 'Final fare not set yet (Route Ref: PKR $standardFare)'
                          : 'Please set the final amount for this booking.',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: Color(0xFF92400E)),
                    ),
                  ),
      const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: C.black,
                      foregroundColor: C.yellow,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => _showSetFinalFareDialog(
                      id,
                      booking,
                      defaultRefFare: standardFare > 0 ? standardFare : 5000,
                    ),
                    child: const Text('Set Final Fare', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                  ),
                ],
              ),
            ),
          ],

          const Divider(height: 1, color: Color(0xFFF0F0F0)),

          // 2. ROUTE STEPPER (Addresses)
          if (pickupAddress.isNotEmpty || dropAddress.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  children: [
                    if (pickupAddress.isNotEmpty)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 3),
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                text: 'Pickup: ',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.black87),
                                children: [
                                  TextSpan(text: pickupAddress, style: const TextStyle(fontWeight: FontWeight.normal, color: Colors.black87)),
                                ],
                              ),
                            ),
                          ),
                          if (pickupCoordinates != null)
                            InkWell(
                              onTap: () => _openMaps(pickupCoordinates['latitude'], pickupCoordinates['longitude']),
                              child: Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(6)),
                                child: const Text('Map 🗺️', style: TextStyle(color: Color(0xFF2563EB), fontSize: 10.5, fontWeight: FontWeight.bold)),
                              ),
                            ),
                        ],
                      ),
                    if (pickupAddress.isNotEmpty && dropAddress.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 3.5, top: 3, bottom: 3),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(width: 1, height: 10, color: const Color(0xFFD1D5DB)),
                        ),
                      ),
                    if (dropAddress.isNotEmpty)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 3),
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                text: 'Dropoff: ',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.black87),
                                children: [
                                  TextSpan(text: dropAddress, style: const TextStyle(fontWeight: FontWeight.normal, color: Colors.black87)),
                                ],
                              ),
                            ),
                          ),
                          if (dropCoordinates != null)
                            InkWell(
                              onTap: () => _openMaps(dropCoordinates['latitude'], dropCoordinates['longitude']),
                              child: Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(6)),
                                child: const Text('Map 🗺️', style: TextStyle(color: Color(0xFF2563EB), fontSize: 10.5, fontWeight: FontWeight.bold)),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),

          // 3. PASSENGER & DRIVER ROWS
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                // Passenger Row
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 13,
                        backgroundColor: Colors.white,
                        child: Icon(Icons.person, size: 15, color: C.black),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(customerName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                            Text(customerPhone.isNotEmpty ? customerPhone : 'No Phone', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                          ],
                        ),
                      ),
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(Icons.call, size: 18, color: Colors.black87),
                        tooltip: 'Call Passenger',
                        onPressed: () => _makeCall(customerPhone),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 18),
                        tooltip: 'WhatsApp Passenger',
                        onPressed: () => _openWhatsApp(customerPhone, 'Hello $customerName, ShanGo Admin regarding your intercity ride from $from to $to.'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Driver Row
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: riderName != null ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: riderName != null ? const Color(0xFFBBF7D0) : const Color(0xFFFDE68A),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: riderName != null ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                        child: Icon(
                          riderName != null ? Icons.two_wheeler : Icons.warning_amber_rounded,
                          size: 15,
                          color: riderName != null ? const Color(0xFF166534) : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              riderName != null ? 'Driver: $riderName' : 'Driver: Not Assigned',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                                color: riderName != null ? const Color(0xFF166534) : const Color(0xFFB45309),
                              ),
                            ),
                            Text(
                              riderName != null ? (riderPhone ?? '') : 'Tap below to assign approved driver',
                              style: TextStyle(
                                fontSize: 11,
                                color: riderName != null ? const Color(0xFF15803D) : const Color(0xFF92400E),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (riderName != null) ...[
                        IconButton(
                          constraints: const BoxConstraints(),
                          padding: const EdgeInsets.all(6),
                          icon: const Icon(Icons.call, size: 18, color: Colors.black87),
                          tooltip: 'Call Driver',
                          onPressed: () => _makeCall(riderPhone),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          constraints: const BoxConstraints(),
                          padding: const EdgeInsets.all(6),
                          icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 18),
                          tooltip: 'WhatsApp Driver',
                          onPressed: () => _openWhatsApp(riderPhone, 'Hello $riderName, ShanGo Intercity Trip assigned: $from to $to. Passenger: $customerName ($customerPhone).'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 4. ACTION BUTTONS
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: riderName == null ? C.yellow : C.black,
                      foregroundColor: riderName == null ? C.black : C.yellow,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      elevation: 0,
                    ),
                    icon: Icon(riderName == null ? Icons.add_link : Icons.swap_horiz_rounded, size: 18),
                    label: Text(
                      riderName == null ? 'Assign Driver & Link' : 'Reassign Driver',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                    onPressed: () => _showAssignDriverDialog(id, booking),
                  ),
                ),
                if (status != 'completed' && status != 'cancelled') ...[
      const SizedBox(width: 8),
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFDCFCE7),
                      foregroundColor: const Color(0xFF166534),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.all(10),
                    ),
                    icon: const Icon(Icons.check_circle_outline, size: 20),
                    tooltip: 'Mark Completed',
                    onPressed: () async {
                      await _rideService.updateIntercityBookingStatus(id, 'completed');
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Booking marked as completed!')));
                    },
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFFEE2E2),
                      foregroundColor: const Color(0xFF991B1B),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.all(10),
                    ),
                    icon: const Icon(Icons.cancel_outlined, size: 20),
                    tooltip: 'Cancel Booking',
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Cancel Intercity Booking?'),
                          content: Text('Are you sure you want to cancel the booking for $from ➔ $to? Notifications will be sent to the passenger and driver.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No, Keep')),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Yes, Cancel Trip'),
                            ),
                          ],
                        ),
                      );

                      if (confirm == true) {
                        await _rideService.updateIntercityBookingStatus(id, 'cancelled');
                        await NotificationService().notifyTripCancelled(
                          fromCity: from,
                          toCity: to,
                          cancelledBy: 'Admin Dispatch',
                          passengerUid: booking['customerId'] ?? booking['userId'],
                          driverUid: booking['riderId'],
                          bookingId: id,
                          reason: 'Trip cancelled by Admin.',
                        );
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Booking cancelled.')));
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showSetFinalFareDialog(
    String bookingId,
    Map<String, dynamic> booking, {
    required int defaultRefFare,
  }) {
    final existingFare = (booking['fare'] as num?)?.toInt() ?? 0;
    final fareCtrl = TextEditingController(text: '${existingFare > 0 ? existingFare : defaultRefFare}');
    final noteCtrl = TextEditingController();
    final fromCity = (booking['fromCity'] ?? 'Origin').toString();
    final toCity = (booking['toCity'] ?? 'Destination').toString();
    final passengerUid = (booking['customerId'] ?? booking['userId'])?.toString();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Confirm Booking & Final Fare', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Route: $fromCity ➔ $toCity (${booking["vehicleType"] ?? "Vehicle"})'),
            const SizedBox(height: 12),
            TextField(
              controller: fareCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Final Amount (PKR)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.attach_money),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note to Passenger (Optional)',
                hintText: 'e.g. Confirmed with AC sedan pickup',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
            onPressed: () async {
              final finalVal = int.tryParse(fareCtrl.text.trim());
              if (finalVal == null || finalVal <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid amount in PKR.')));
                return;
              }
              Navigator.pop(ctx);
              await _rideService.adminSetIntercityFinalFare(
                bookingId: bookingId,
                finalFare: finalVal,
                adminNote: noteCtrl.text.trim(),
              );
              if (passengerUid != null && passengerUid.isNotEmpty) {
                await NotificationService().notifyPassengerFareConfirmed(
                  passengerUid: passengerUid,
                  fromCity: fromCity,
                  toCity: toCity,
                  finalFare: finalVal,
                  bookingId: bookingId,
                  adminNote: noteCtrl.text.trim(),
                );
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Final fare PKR $finalVal confirmed & passenger notified!'), backgroundColor: Colors.green),
                );
              }
            },
            child: const Text('Confirm Fare', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 5: ROUTES, VEHICLES & PRICING MANAGEMENT
  // ==========================================
  Widget _buildRoutesAndPricingTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header & Quick Action Buttons
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: C.black,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.tune, color: C.yellow, size: 24),
                    SizedBox(width: 8),
                    Text(
                      'Cities, Vehicles & Pricing Control',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Add or update intercity routes, vehicle categories, and fixed pricing. Changes reflect instantly in the passenger on-demand booking screen.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add_road, size: 16),
                      label: const Text('+ Add City Route', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      style: ElevatedButton.styleFrom(backgroundColor: C.yellow, foregroundColor: C.black),
                      onPressed: () => _showAddEditRouteDialog(),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('+ Add Vehicle Type', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: C.black),
                      onPressed: () => _showAddEditVehicleDialog(),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                      label: const Text('Seed / Restore Defaults', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.white)),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white30)),
                      onPressed: () async {
                        await _rideService.seedDefaultIntercityRoutesAndVehicles();
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Default routes & vehicles seeded to Firestore!')));
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section -1: Official Admin Helpline & WhatsApp Settings
          StreamBuilder<Map<String, dynamic>>(
            stream: _rideService.streamAdminContactInfo(),
            builder: (context, snapshot) {
              final contact = snapshot.data ?? RideService.defaultAdminContact;
              final adminPhone = (contact['adminPhone'] as String?)?.isNotEmpty == true
                  ? contact['adminPhone'] as String
                  : '+923451234567';
              final adminWhatsApp = (contact['adminWhatsApp'] as String?)?.isNotEmpty == true
                  ? contact['adminWhatsApp'] as String
                  : adminPhone;
              final adminEmail = (contact['adminEmail'] as String?)?.isNotEmpty == true
                  ? contact['adminEmail'] as String
                  : 'info@jabirulabs.com';
              final supportAddress = (contact['supportAddress'] as String?)?.isNotEmpty == true
                  ? contact['supportAddress'] as String
                  : 'Bannu / Peshawar, Khyber Pakhtunkhwa, Pakistan';

              return Container(
                margin: const EdgeInsets.only(bottom: 20),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [const Color(0xFF1E293B), Colors.grey.shade900],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 3))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF25D366).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.support_agent, color: Color(0xFF25D366), size: 24),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Official Admin Helpline & WhatsApp',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15),
                              ),
                              Text(
                                'Riders & passengers connect to these numbers across the app',
                                style: TextStyle(color: Colors.white70, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.edit, size: 14),
                          label: const Text('Edit Contact', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: C.yellow,
                            foregroundColor: C.black,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () => _showEditAdminContactDialog(
                            currentPhone: adminPhone,
                            currentWhatsApp: adminWhatsApp,
                            currentEmail: adminEmail,
                            currentAddress: supportAddress,
                          ),
                        ),
                      ],
                    ),
                    const Divider(color: Colors.white24, height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.phone, color: Colors.lightBlueAccent, size: 16),
                                    SizedBox(width: 6),
                                    Text('Helpline / Call', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  adminPhone,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
                                ),
                                const SizedBox(height: 6),
                                InkWell(
                                  onTap: () => _makeCall(adminPhone),
                                  child: const Text('Test Call ↗', style: TextStyle(color: Colors.lightBlueAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.chat, color: Color(0xFF25D366), size: 16),
                                    SizedBox(width: 6),
                                    Text('Admin WhatsApp', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  adminWhatsApp,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
                                ),
                                const SizedBox(height: 6),
                                InkWell(
                                  onTap: () => _openWhatsApp(adminWhatsApp, 'ShanGo Admin helpline test message.'),
                                  child: const Text('Test Chat ↗', style: TextStyle(color: Color(0xFF25D366), fontSize: 11, fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.email_outlined, color: Colors.white60, size: 14),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Support Email: $adminEmail  •  Address: $supportAddress',
                              style: const TextStyle(color: Colors.white70, fontSize: 11),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // Section 0: Local In-City Fare & Commission Rates
          const Text('Local In-City GPS Fare & Commission', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 10),

          StreamBuilder<Map<String, dynamic>>(
            stream: _rideService.streamLocalPricing(),
            builder: (context, snapshot) {
              final pricing = snapshot.data ?? {'commissionPercent': 15.0, 'vehicleRates': VehicleCatalog.defaultVehicleRatesMap()};
              final comm = (pricing['commissionPercent'] as num?)?.toDouble() ?? 15.0;

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade300),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: C.yellow.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
                          child: const Icon(Icons.calculate, color: C.black, size: 22),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Local Ride Per-Vehicle Pricing', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                              Text('Platform Fee: ${comm.toStringAsFixed(0)}% • Fare = Base + (km × Per Km Rate)', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.edit, size: 14),
                          label: const Text('Edit Rates', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
                          onPressed: () => _showEditLocalPricingDialog(pricing),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: VehicleCatalog.localVehicles.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final v = VehicleCatalog.localVehicles[i];
                        final vBase = VehicleCatalog.getBaseFare(v.key, pricing);
                        final vPerKm = VehicleCatalog.getPerKmRate(v.key, pricing);
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Row(
                            children: [
                              Image.asset(
                                v.imageAsset,
                                width: 32,
                                height: 32,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Icon(v.fallbackIcon, size: 22),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  v.displayName,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                                ),
                              ),
                              Text(
                                'Base PKR ${vBase.toStringAsFixed(0)} + ${vPerKm.toStringAsFixed(0)}/km',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFF166534)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),

          // Section 0.5: Remote App Version & Force Update Control
          const Text('App Version & Play Store Update Control', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 10),

          StreamBuilder<AppVersionInfo>(
            stream: AppVersionService().streamVersionInfo(),
            builder: (context, snapshot) {
              final info = snapshot.data ?? AppVersionInfo.defaultInfo();
              final isLocked = info.forceUpdate ||
                  info.minBuildNumber > AppVersionService.currentAppBuildNumber ||
                  AppVersionService.compareVersions(AppVersionService.currentAppVersion, info.minVersion) < 0;

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isLocked ? Colors.red.shade300 : Colors.grey.shade300),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: (isLocked ? Colors.red : Colors.green).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            isLocked ? Icons.system_security_update_warning_rounded : Icons.system_update_rounded,
                            color: isLocked ? Colors.red.shade700 : Colors.green.shade700,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isLocked ? 'Force Update ACTIVE (Older Apps Blocked)' : 'App Version Gate (Normal)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: isLocked ? Colors.red.shade900 : Colors.black87,
                                ),
                              ),
                              Text(
                                'Manage release version & update URLs in Firebase',
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.edit, size: 14),
                          label: const Text('Configure', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
                          onPressed: () => _showEditVersionDialog(info),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: _buildMetricMini(
                            'Installed Version',
                            'v${AppVersionService.currentAppVersion}',
                            Icons.phone_android,
                            Colors.blue.shade700,
                          ),
                        ),
            const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricMini(
                            'Required Min Version',
                            'v${info.minVersion}',
                            Icons.verified_outlined,
                            isLocked ? Colors.red.shade700 : Colors.green.shade700,
                          ),
                        ),
            const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricMini(
                            'Build Code',
                            '#${info.minBuildNumber}',
                            Icons.numbers,
                            Colors.purple.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: C.grey,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            info.updateUrl.contains('play.google.com') ? Icons.shop_two_rounded : Icons.link_rounded,
                            size: 16,
                            color: Colors.black54,
                          ),
              const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              info.updateUrl,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.black87),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),

          // Section 1: Configured Routes
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Intercity Routes & Base Fares', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ],
          ),
          const SizedBox(height: 10),

          StreamBuilder<List<Map<String, dynamic>>>(
            stream: _rideService.streamIntercityRoutes(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: C.yellow)));
              }

              final routes = snapshot.data ?? [];
              if (routes.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade200)),
                  child: Center(
                    child: Column(
                      children: [
                        const Icon(Icons.alt_route, size: 40, color: Colors.black38),
                        const SizedBox(height: 8),
                        const Text('No routes configured yet in database.', style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        const Text('Tap "Seed / Restore Defaults" above to load standard Bannu, Peshawar, Islamabad routes.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            await _rideService.seedDefaultIntercityRoutesAndVehicles();
                            messenger.showSnackBar(const SnackBar(content: Text('Default routes loaded!')));
                          },
                          child: const Text('Seed Standard Rates'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: routes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final r = routes[index];
                  final routeId = r['id'] ?? '';
                  final from = r['from'] ?? 'Bannu';
                  final to = r['to'] ?? 'Peshawar';
                  final distance = r['distanceKm'] ?? 0;
                  final duration = r['durationText'] ?? '';
                  final baseFares = (r['baseFares'] as Map<String, dynamic>?) ?? {};

                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade200),
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  const Icon(Icons.directions, color: C.black, size: 20),
                      const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '$from ➔ $to',
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit, color: Colors.blue, size: 20),
                                  tooltip: 'Edit Route & Pricing',
                                  onPressed: () => _showAddEditRouteDialog(r),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                  tooltip: 'Delete Route',
                                  onPressed: () => _showDeleteRouteDialog(routeId, from, to),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Text(
                          'Distance: $distance km • Duration: $duration',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w600),
                        ),
                        const Divider(height: 16),
                        const Text('Vehicle Fixed Fares:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black54)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: baseFares.entries.map((entry) {
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: C.grey,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${entry.key}: PKR ${entry.value}',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),

          const SizedBox(height: 24),

          // Section 2: Configured Vehicle Types
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Fleet & Vehicle Categories', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ],
          ),
          const SizedBox(height: 10),

          StreamBuilder<List<Map<String, dynamic>>>(
            stream: _rideService.streamIntercityVehicles(),
            builder: (context, snapshot) {
              final vehicles = snapshot.data ?? [];
              if (vehicles.isEmpty) {
                return const Text('No custom vehicle types configured.', style: TextStyle(fontSize: 12, color: Colors.black54));
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: vehicles.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final v = vehicles[index];
                  final vehicleId = v['id'] ?? '';
                  final title = v['title'] ?? v['key'] ?? '';
                  final subtitle = v['subtitle'] ?? '';
                  final capacity = v['capacity'] ?? 4;

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$title (Capacity: $capacity Pax)', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                              if (subtitle.isNotEmpty)
                                Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.black54)),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, size: 18, color: Colors.blue),
                              onPressed: () => _showAddEditVehicleDialog(v),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              onPressed: () async {
                                await _rideService.deleteIntercityVehicle(vehicleId);
                                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vehicle type deleted.')));
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  void _showAddEditRouteDialog([Map<String, dynamic>? existing]) {
    final isEditing = existing != null;
    final fromController = TextEditingController(text: existing?['from'] ?? 'Bannu');
    final toController = TextEditingController(text: existing?['to'] ?? 'Peshawar');
    final distanceController = TextEditingController(text: '${existing?["distanceKm"] ?? 180}');
    final durationController = TextEditingController(text: existing?['durationText'] ?? '3.5 Hours');

    final Map<String, dynamic> existingFares = (existing?['baseFares'] as Map<String, dynamic>?) ?? {};
    final Map<String, dynamic> existingSeatFares = (existing?['seatFares'] as Map<String, dynamic>?) ?? {};
    final Map<String, dynamic> existingTotalSeats = (existing?['totalSeats'] as Map<String, dynamic>?) ?? {};

    final defaultConfig = <String, ({int seats, int seatPrice, int fullPrice})>{
      'Car': (
        seats: (existingTotalSeats['Car'] as num?)?.toInt() ?? 4,
        seatPrice: (existingSeatFares['Car'] as num?)?.toInt() ?? 1800,
        fullPrice: (existingFares['Car'] as num?)?.toInt() ?? (existingFares['AC Sedan Car'] as num?)?.toInt() ?? 6000,
      ),
      'Wagon': (
        seats: (existingTotalSeats['Wagon'] as num?)?.toInt() ?? 7,
        seatPrice: (existingSeatFares['Wagon'] as num?)?.toInt() ?? 1600,
        fullPrice: (existingFares['Wagon'] as num?)?.toInt() ?? (existingFares['HiAce / 7-Seater'] as num?)?.toInt() ?? 9500,
      ),
      'Bus': (
        seats: (existingTotalSeats['Bus'] as num?)?.toInt() ?? 30,
        seatPrice: (existingSeatFares['Bus'] as num?)?.toInt() ?? 700,
        fullPrice: (existingFares['Bus'] as num?)?.toInt() ?? 15000,
      ),
      'Truck': (
        seats: (existingTotalSeats['Truck'] as num?)?.toInt() ?? 1,
        seatPrice: (existingSeatFares['Truck'] as num?)?.toInt() ?? (existingFares['Truck'] as num?)?.toInt() ?? 14000,
        fullPrice: (existingFares['Truck'] as num?)?.toInt() ?? 14000,
      ),
      'Ambulance': (
        seats: (existingTotalSeats['Ambulance'] as num?)?.toInt() ?? 1,
        seatPrice: (existingSeatFares['Ambulance'] as num?)?.toInt() ?? (existingFares['Ambulance'] as num?)?.toInt() ?? 12000,
        fullPrice: (existingFares['Ambulance'] as num?)?.toInt() ?? 12000,
      ),
    };

    final Map<String, TextEditingController> seatsCtrls = {};
    final Map<String, TextEditingController> seatPriceCtrls = {};
    final Map<String, TextEditingController> fullPriceCtrls = {};
    for (final entry in defaultConfig.entries) {
      seatsCtrls[entry.key] = TextEditingController(text: '${entry.value.seats}');
      seatPriceCtrls[entry.key] = TextEditingController(text: '${entry.value.seatPrice}');
      fullPriceCtrls[entry.key] = TextEditingController(text: '${entry.value.fullPrice}');
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEditing ? 'Edit Intercity Route' : 'Add New Intercity Route', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: fromController,
                  decoration: const InputDecoration(labelText: 'Origin / From City (e.g. Bannu)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: toController,
                  decoration: const InputDecoration(labelText: 'Destination / To City (e.g. Islamabad)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: distanceController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Distance (KM)', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: durationController,
                        decoration: const InputDecoration(labelText: 'Duration (e.g. 4.0 Hours)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Vehicle Seats, 1-Seat Price & Full Vehicle Price (PKR):',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ...VehicleCatalog.intercityVehicles.map((v) {
                  final k = v.key;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: C.grey,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(v.fallbackIcon, size: 18, color: C.black),
                            const SizedBox(width: 6),
                            Text(v.displayName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: seatsCtrls[k],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Total Seats',
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: seatPriceCtrls[k],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: '1 Seat (PKR)',
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: fullPriceCtrls[k],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Full Veh (PKR)',
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
            onPressed: () async {
              final from = fromController.text.trim();
              final to = toController.text.trim();
              if (from.isEmpty || to.isEmpty) return;

              final Map<String, int> baseFares = {};
              final Map<String, int> seatFares = {};
              final Map<String, int> totalSeats = {};

              for (final k in defaultConfig.keys) {
                final def = defaultConfig[k]!;
                final seatsVal = (int.tryParse(seatsCtrls[k]!.text.trim()) ?? def.seats).clamp(1, 100);
                final fullVal = (int.tryParse(fullPriceCtrls[k]!.text.trim()) ?? def.fullPrice).clamp(100, 1000000);
                final seatVal = (int.tryParse(seatPriceCtrls[k]!.text.trim()) ?? def.seatPrice).clamp(50, 1000000);
                totalSeats[k] = seatsVal;
                baseFares[k] = fullVal;
                seatFares[k] = seatVal;
              }
              // Keep legacy keys synced for backward compatibility
              baseFares['AC Sedan Car'] = baseFares['Car'] ?? 6000;
              baseFares['HiAce / 7-Seater'] = baseFares['Wagon'] ?? 9500;

              final routeData = {
                'from': from,
                'to': to,
                'distanceKm': double.tryParse(distanceController.text.trim()) ?? 100,
                'durationText': durationController.text.trim(),
                'baseFares': baseFares,
                'seatFares': seatFares,
                'totalSeats': totalSeats,
              };

              Navigator.pop(ctx);
              if (isEditing) {
                await _rideService.updateIntercityRoute(existing['id'], routeData);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Route $from ➔ $to updated!')));
              } else {
                await _rideService.addIntercityRoute(routeData);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Route $from ➔ $to added successfully!')));
              }
            },
            child: Text(isEditing ? 'Save Changes' : 'Add Route'),
          ),
        ],
      ),
    );
  }

  void _showDeleteRouteDialog(String routeId, String from, String to) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Route', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to delete the route $from ➔ $to?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(ctx);
              await _rideService.deleteIntercityRoute(routeId);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Route $from ➔ $to deleted.')));
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showAddEditVehicleDialog([Map<String, dynamic>? existing]) {
    final isEditing = existing != null;
    final keyController = TextEditingController(text: existing?['key'] ?? '');
    final titleController = TextEditingController(text: existing?['title'] ?? '');
    final subtitleController = TextEditingController(text: existing?['subtitle'] ?? '');
    final capacityController = TextEditingController(text: '${existing?["capacity"] ?? 4}');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEditing ? 'Edit Vehicle Type' : 'Add Vehicle Category', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: keyController,
              decoration: const InputDecoration(labelText: 'Unique Key (e.g. Luxury SUV)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: titleController,
              decoration: const InputDecoration(labelText: 'Display Title (e.g. Prado / Land Cruiser)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: subtitleController,
              decoration: const InputDecoration(labelText: 'Subtitle (e.g. 4x4 Luxury, 6-7 Pax)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: capacityController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Passenger Capacity', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
            onPressed: () async {
              final key = keyController.text.trim();
              if (key.isEmpty) return;

              final data = {
                'key': key,
                'title': titleController.text.trim().isNotEmpty ? titleController.text.trim() : key,
                'subtitle': subtitleController.text.trim(),
                'capacity': int.tryParse(capacityController.text.trim()) ?? 4,
              };

              Navigator.pop(ctx);
              if (isEditing) {
                await _rideService.updateIntercityVehicle(existing['id'], data);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Vehicle $key updated.')));
              } else {
                await _rideService.addIntercityVehicle(data);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Vehicle $key added.')));
              }
            },
            child: Text(isEditing ? 'Save' : 'Add'),
          ),
        ],
      ),
    );
  }

  void _showEditAdminContactDialog({
    required String currentPhone,
    required String currentWhatsApp,
    required String currentEmail,
    required String currentAddress,
  }) {
    final phoneController = TextEditingController(text: currentPhone);
    final waController = TextEditingController(text: currentWhatsApp);
    final emailController = TextEditingController(text: currentEmail);
    final addressController = TextEditingController(text: currentAddress);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: Color(0xFF25D366)),
            SizedBox(width: 8),
            Text('Admin Contact & Helpline', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Set the official phone number and WhatsApp where drivers and passengers can reach ShanGo Admin. Changes reflect immediately across all user apps:',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Admin Helpline Phone (Calls)',
                  hintText: 'e.g. +923440986366 or 03440986366',
                  prefixIcon: Icon(Icons.phone, color: Colors.blue),
                  border: OutlineInputBorder(),
                  helperText: 'Dials when users tap Call Helpline',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: waController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Admin WhatsApp Number',
                  hintText: 'e.g. +923440986366',
                  prefixIcon: Icon(Icons.chat, color: Color(0xFF25D366)),
                  border: OutlineInputBorder(),
                  helperText: 'Opens WhatsApp chat when users tap Admin WhatsApp',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Support Email',
                  hintText: 'e.g. info@jabirulabs.com',
                  prefixIcon: Icon(Icons.email, color: Colors.purple),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: addressController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Support / Office Address',
                  hintText: 'e.g. Bannu / Peshawar, KPK',
                  prefixIcon: Icon(Icons.location_on, color: Colors.red),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
            onPressed: () async {
              final newPhone = phoneController.text.trim();
              final newWa = waController.text.trim();
              final newEmail = emailController.text.trim();
              final newAddress = addressController.text.trim();

              if (newPhone.isEmpty || newWa.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please provide both Phone and WhatsApp number.')),
                );
                return;
              }

              Navigator.pop(ctx);
              await _rideService.updateAdminContactInfo(
                adminPhone: newPhone,
                adminWhatsApp: newWa,
                adminEmail: newEmail.isNotEmpty ? newEmail : null,
                supportAddress: newAddress.isNotEmpty ? newAddress : null,
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('✅ Admin contact info saved! Phone: $newPhone, WhatsApp: $newWa'),
                    backgroundColor: Colors.green.shade800,
                  ),
                );
              }
            },
            child: const Text('Save Contact Info', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showEditLocalPricingDialog(Map<String, dynamic> currentPricing) {
    final currentComm = (currentPricing['commissionPercent'] as num?)?.toDouble() ?? 15.0;
    final commController = TextEditingController(text: currentComm.toStringAsFixed(0));
    final Map<String, TextEditingController> baseControllers = {};
    final Map<String, TextEditingController> perKmControllers = {};
    for (final v in VehicleCatalog.localVehicles) {
      baseControllers[v.key] = TextEditingController(
        text: VehicleCatalog.getBaseFare(v.key, currentPricing).toStringAsFixed(0),
      );
      perKmControllers[v.key] = TextEditingController(
        text: VehicleCatalog.getPerKmRate(v.key, currentPricing).toStringAsFixed(0),
      );
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.edit_road, color: C.black),
            SizedBox(width: 8),
            Expanded(child: Text('Per-Vehicle Local Pricing', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Configure base fare and per-km rate for each vehicle type:',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: commController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Platform Fee (%)',
                    prefixIcon: Icon(Icons.percent, color: Colors.orange),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                for (final v in VehicleCatalog.localVehicles) ...[
                  Row(
                    children: [
                      Image.asset(
                        v.imageAsset,
                        width: 24,
                        height: 24,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(v.fallbackIcon, size: 18),
                      ),
                      const SizedBox(width: 6),
                      Text(v.displayName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: baseControllers[v.key],
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Base (PKR)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
          const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: perKmControllers[v.key],
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Per Km (PKR)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
            onPressed: () async {
              final newComm = double.tryParse(commController.text.trim()) ?? currentComm;
              final Map<String, Map<String, double>> rates = {};
              for (final v in VehicleCatalog.localVehicles) {
                rates[v.key] = {
                  'baseFare': double.tryParse(baseControllers[v.key]!.text.trim()) ?? v.defaultBaseFare,
                  'perKmRate': double.tryParse(perKmControllers[v.key]!.text.trim()) ?? v.defaultPerKmRate,
                };
              }

              Navigator.pop(ctx);
              await _rideService.updateLocalPricing(
                commissionPercent: newComm,
                vehicleRates: rates,
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('✅ Per-vehicle local pricing saved!'),
                    backgroundColor: Colors.green.shade800,
                  ),
                );
              }
            },
            child: const Text('Save All Rates', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showEditVersionDialog(AppVersionInfo current) {
    final minVerController = TextEditingController(text: current.minVersion);
    final minBuildController = TextEditingController(text: current.minBuildNumber.toString());
    final latestVerController = TextEditingController(text: current.latestVersion);
    final urlController = TextEditingController(text: current.updateUrl);
    final titleController = TextEditingController(text: current.title);
    final msgController = TextEditingController(text: current.message);
    final notesController = TextEditingController(text: current.releaseNotes);
    bool forceUpdate = current.forceUpdate;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.system_update_rounded, color: C.black),
              SizedBox(width: 8),
              Text('App Release & Version Gate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'When you release an update on Google Play or website, set the minimum required version below. Older apps will immediately stop working and direct users to update.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minVerController,
                        decoration: const InputDecoration(
                          labelText: 'Min Version',
                          hintText: 'e.g. 1.0.1',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: minBuildController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Min Build Code',
                          hintText: 'e.g. 2',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: latestVerController,
                  decoration: const InputDecoration(
                    labelText: 'Latest Display Version',
                    hintText: 'e.g. 1.0.1',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: urlController,
                  decoration: const InputDecoration(
                    labelText: 'Play Store or Website URL',
                    hintText: 'https://play.google.com/store/apps/details?id=com.jabirulabs.shango',
                    border: OutlineInputBorder(),
                    helperText: 'Opens Play Store app or browser on click',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Popup Alert Title',
                    hintText: 'New Update Available!',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: msgController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Popup Message',
                    hintText: 'Please update the app to continue using our services.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Release Notes (Optional)',
                    hintText: '• Improved live GPS tracking\n• Bug fixes',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: forceUpdate ? Colors.red.shade50 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: forceUpdate ? Colors.red.shade300 : Colors.grey.shade300),
                  ),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Force Update Kill Switch', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: Text(
                      forceUpdate
                          ? 'ACTIVE: Blocks all current app instances immediately!'
                          : 'INACTIVE: Blocks only apps below the Min Version.',
                      style: TextStyle(fontSize: 11, color: forceUpdate ? Colors.red.shade900 : Colors.black54),
                    ),
                    value: forceUpdate,
                    thumbColor: const WidgetStatePropertyAll(Colors.red),
                    onChanged: (val) => setDialogState(() => forceUpdate = val),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: C.black, foregroundColor: C.yellow),
              onPressed: () async {
                final minVer = minVerController.text.trim();
                final minBuild = int.tryParse(minBuildController.text.trim()) ?? 1;
                final latestVer = latestVerController.text.trim();
                final url = urlController.text.trim();
                final title = titleController.text.trim();
                final msg = msgController.text.trim();
                final notes = notesController.text.trim();

                Navigator.pop(ctx);
                await AppVersionService().updateVersionSettings(
                  minVersion: minVer.isNotEmpty ? minVer : '1.0.0',
                  minBuildNumber: minBuild,
                  latestVersion: latestVer.isNotEmpty ? latestVer : minVer,
                  forceUpdate: forceUpdate,
                  updateUrl: url.isNotEmpty ? url : 'https://play.google.com/store/apps/details?id=com.jabirulabs.shango',
                  title: title.isNotEmpty ? title : 'New Update Available!',
                  message: msg.isNotEmpty ? msg : 'Please update the app to continue using ShanGo.',
                  releaseNotes: notes,
                );

                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('✅ Version settings saved! Min Version: $minVer (Build #$minBuild)'),
                      backgroundColor: Colors.green.shade800,
                    ),
                  );
                }
              },
              child: const Text('Save & Broadcast', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricMini(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade700, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  void _showManageDriverWalletDialog(Map<String, dynamic> rider) {
    final String uid = (rider['uid'] ?? '').toString();
    final String name = (rider['name'] ?? 'Driver').toString();
    final int currentBalance = ((rider['walletBalance'] as num?)?.toDouble() ?? 0.0).round();
    final amountCtrl = TextEditingController(text: '1000');
    final noteCtrl = TextEditingController();
    String mode = 'credit'; // 'credit' | 'set_balance' | 'debit'
    bool saving = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Manage Driver Wallet', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const SizedBox(height: 3),
              Text(
                '$name • Current: PKR $currentBalance',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: currentBalance > 0 ? const Color(0xFF166534) : Colors.red.shade700,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('+ Add Amount', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      selected: mode == 'credit',
                      selectedColor: const Color(0xFFDCFCE7),
                      onSelected: (_) => setDialogState(() => mode = 'credit'),
                    ),
                    ChoiceChip(
                      label: const Text('Set Exact', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      selected: mode == 'set_balance',
                      selectedColor: C.yellow,
                      onSelected: (_) => setDialogState(() => mode = 'set_balance'),
                    ),
                    ChoiceChip(
                      label: const Text('- Deduct', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      selected: mode == 'debit',
                      selectedColor: const Color(0xFFFEE2E2),
                      onSelected: (_) => setDialogState(() => mode = 'debit'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [0, 500, 1000, 2000, 5000].map((v) {
                    if (v == 0 && mode != 'set_balance') return const SizedBox.shrink();
                    return ActionChip(
                      label: Text('PKR $v', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                      backgroundColor: C.grey,
                      onPressed: () => setDialogState(() => amountCtrl.text = '$v'),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: mode == 'credit'
                        ? 'Amount to Add (PKR)'
                        : (mode == 'debit' ? 'Amount to Deduct (PKR)' : 'New Wallet Balance (PKR)'),
                    prefixIcon: const Icon(Icons.payments_rounded),
                    filled: true,
                    fillColor: C.grey,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                    labelText: 'Admin Note (Optional)',
                    hintText: 'e.g. Manual cash received by Admin',
                    prefixIcon: const Icon(Icons.notes_rounded),
                    filled: true,
                    fillColor: C.grey,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: C.black,
                foregroundColor: C.yellow,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final val = int.tryParse(amountCtrl.text.trim());
                      if (val == null || val < 0 || (mode != 'set_balance' && val <= 0)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please enter a valid PKR amount.')),
                        );
                        return;
                      }
                      setDialogState(() => saving = true);
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        final note = noteCtrl.text.trim().isNotEmpty
                            ? noteCtrl.text.trim()
                            : (mode == 'credit'
                                ? 'Manual recharge by Admin (+PKR $val)'
                                : (mode == 'debit'
                                    ? 'Manual deduction by Admin (-PKR $val)'
                                    : 'Wallet balance set by Admin (PKR $val)'));
                        final newBal = await _rideService.adjustDriverWallet(
                          driverUid: uid,
                          amount: val,
                          mode: mode,
                          source: 'manual_admin',
                          note: note,
                        );
                        await NotificationService().notifyDriverWalletUpdated(
                          driverUid: uid,
                          newBalance: newBal,
                          actionSummary: note,
                        );
                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('$name wallet updated to PKR $newBal!'),
                            backgroundColor: Colors.green,
                          ),
                        );
                      } finally {
                        if (dialogCtx.mounted) setDialogState(() => saving = false);
                      }
                    },
              child: saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.yellow))
                  : const Text('Save Wallet', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
  }

  void _showAssignDriverDialog(String bookingId, Map<String, dynamic> booking) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 660),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => AssignDriverModal(
        bookingId: bookingId,
        booking: booking,
        onAssigned: () {
          Navigator.pop(ctx);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Driver assigned and linked with passenger!'), backgroundColor: Colors.green),
            );
          }
        },
      ),
    );
  }
}

class AssignDriverModal extends StatefulWidget {
  final String bookingId;
  final Map<String, dynamic> booking;
  final VoidCallback onAssigned;

  const AssignDriverModal({
    super.key,
    required this.bookingId,
    required this.booking,
    required this.onAssigned,
  });

  @override
  State<AssignDriverModal> createState() => _AssignDriverModalState();
}

class _DriverAssignStatus {
  final bool isOnline;
  final bool isBusyLocal;
  final bool isBusyIntercity;
  final bool isBusy;
  final bool isAvailableForScheduled;
  final bool canSelect;
  final bool isOutOfCity;
  final int walletBalance;
  final bool hasWalletBalance;
  final LatLng? location;
  final String cityLabel;
  final String lastAddress;
  final String agoText;
  final double? distKmFromOrigin;
  final String busyText;

  const _DriverAssignStatus({
    required this.isOnline,
    required this.isBusyLocal,
    required this.isBusyIntercity,
    required this.isBusy,
    required this.isAvailableForScheduled,
    required this.canSelect,
    required this.isOutOfCity,
    required this.walletBalance,
    required this.hasWalletBalance,
    required this.location,
    required this.cityLabel,
    required this.lastAddress,
    required this.agoText,
    required this.distKmFromOrigin,
    required this.busyText,
  });
}

class _AssignDriverModalState extends State<AssignDriverModal> {
  final RideService _rideService = RideService();
  final TextEditingController _driverNameController = TextEditingController();
  final TextEditingController _driverPhoneController = TextEditingController();
  final TextEditingController _fareController = TextEditingController();
  final TextEditingController _driverSearchController = TextEditingController();

  late final Stream<List<Map<String, dynamic>>> _bookingsStream;
  late final Stream<List<OnlineRiderInfo>> _onlineRidersStream;
  late final Stream<List<RideModel>> _allRidesStream;
  late final Stream<List<Map<String, dynamic>>> _ridersStream;

  String? _selectedRiderUid;
  bool _saving = false;
  String _selectedVehicleFilter = 'all';
  String _driverSearchQuery = '';

  bool _matchesVehicle(String? vehicleType, String filterKey) {
    if (filterKey == 'all') return true;
    return VehicleCatalog.normalizeKey(vehicleType) == filterKey;
  }

  String _formatDriverAgo(dynamic ts) {
    if (ts is! Timestamp) return 'No GPS';
    final diff = DateTime.now().difference(ts.toDate());
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  LatLng? _resolveOriginCoords() {
    final pLat = widget.booking['pickupLat'];
    final pLng = widget.booking['pickupLng'];
    if (pLat is num && pLng is num) {
      return LatLng(pLat.toDouble(), pLng.toDouble());
    }
    final fromCity = (widget.booking['fromCity'] ?? '').toString().trim().toLowerCase();
    if (fromCity.isEmpty) return null;
    for (final entry in RideService.knownCities.entries) {
      final k = entry.key.toLowerCase();
      if (fromCity == k || fromCity.contains(k) || k.contains(fromCity)) {
        return entry.value;
      }
    }
    return null;
  }

  _DriverAssignStatus _evaluateDriverStatus(
    Map<String, dynamic> d,
    Map<String, OnlineRiderInfo> onlineMap,
    Map<String, RideModel> activeLocalRides,
    Map<String, List<Map<String, dynamic>>> driverActiveTrips,
    LatLng? originCoords,
  ) {
    final uid = (d['uid'] as String?) ?? '';
    final onlineInfo = onlineMap[uid];
    final bool isOnline = onlineInfo != null;
    final bool isAvailableForScheduled = d['isAvailableForScheduled'] ?? true;

    final localRide = activeLocalRides[uid];
    final activeTrips = driverActiveTrips[uid] ?? [];
    final bool isBusyLocal = localRide != null;
    final bool isBusyIntercity = activeTrips.isNotEmpty;
    final bool isBusy = isBusyLocal || isBusyIntercity;
    final bool canSelect = !isBusy && isAvailableForScheduled;

    String busyText = '';
    if (isBusyLocal) {
      busyText = 'ON LOCAL RIDE (${localRide.status.toUpperCase()})';
    } else if (isBusyIntercity) {
      final first = activeTrips.first;
      busyText = 'SCHEDULED: ${first["fromCity"] ?? "City"} ➔ ${first["toCity"] ?? "City"}';
    }

    LatLng? driverLoc = onlineInfo?.location;
    if (driverLoc == null && d['lastLat'] is num && d['lastLng'] is num) {
      driverLoc = LatLng((d['lastLat'] as num).toDouble(), (d['lastLng'] as num).toDouble());
    }

    String cityLabel = (d['lastCity'] as String?)?.trim() ?? '';
    if (cityLabel.isEmpty && driverLoc != null) {
      cityLabel = RideService.inferNearestCityName(driverLoc);
    }
    if (cityLabel.isEmpty) {
      cityLabel = 'Location Unknown';
    }

    final String lastAddress = (d['lastAddress'] as String?)?.trim() ?? '';
    final String agoText = isOnline ? 'Live now' : _formatDriverAgo(d['lastLocationUpdatedAt']);

    double? distKm;
    if (driverLoc != null && originCoords != null) {
      distKm = LocationService.getDistanceBetween(driverLoc, originCoords) / 1000.0;
    }
    final bool isOutOfCity = distKm != null && distKm > 35.0;
    final int walletBal = ((d['walletBalance'] as num?)?.toDouble() ?? 0.0).round();

    return _DriverAssignStatus(
      isOnline: isOnline,
      isBusyLocal: isBusyLocal,
      isBusyIntercity: isBusyIntercity,
      isBusy: isBusy,
      isAvailableForScheduled: isAvailableForScheduled,
      canSelect: canSelect,
      isOutOfCity: isOutOfCity,
      walletBalance: walletBal,
      hasWalletBalance: walletBal > 0,
      location: driverLoc,
      cityLabel: cityLabel,
      lastAddress: lastAddress,
      agoText: agoText,
      distKmFromOrigin: distKm,
      busyText: busyText,
    );
  }

  List<Map<String, dynamic>> _sortDriversForBooking(
    List<Map<String, dynamic>> list,
    Map<String, _DriverAssignStatus> statusMap,
  ) {
    final sorted = List<Map<String, dynamic>>.from(list);
    sorted.sort((a, b) {
      final sA = statusMap[a['uid']];
      final sB = statusMap[b['uid']];
      int rank(_DriverAssignStatus? s) {
        if (s == null) return 99;
        if (s.canSelect && !s.isOutOfCity && s.isOnline) return 0;
        if (s.canSelect && !s.isOutOfCity) return 1;
        if (s.canSelect && s.isOnline) return 2;
        if (s.canSelect) return 3;
        if (!s.isBusy) return 4;
        return 5;
      }

      final rCmp = rank(sA).compareTo(rank(sB));
      if (rCmp != 0) return rCmp;
      final dA = sA?.distKmFromOrigin ?? 99999.0;
      final dB = sB?.distKmFromOrigin ?? 99999.0;
      return dA.compareTo(dB);
    });
    return sorted;
  }

  String _safeDriverName(Map<String, dynamic> driver) {
    final rawName = driver['name'];
    if (rawName != null &&
        rawName.toString().trim().isNotEmpty &&
        rawName.toString().trim().toLowerCase() != 'null') {
      return rawName.toString().trim();
    }
    return 'Driver (${driver['phone'] ?? 'No Phone'})';
  }

  void _selectDriver(Map<String, dynamic> driver) {
    final name = _safeDriverName(driver);
    final phone = (driver['phone'] ?? '').toString().trim();

    setState(() {
      _selectedRiderUid = driver['uid'];
      _driverNameController.text = name;
      _driverPhoneController.text = phone;
      _driverSearchQuery = '';
      _driverSearchController.clear();
    });
  }

  Widget _buildDriverTile(
    Map<String, dynamic> d,
    Map<String, _DriverAssignStatus> statusMap, {
    VoidCallback? onSelected,
  }) {
    final uid = d['uid'] as String? ?? '';
    final status = statusMap[uid];
    final bool canSelect = status?.canSelect ?? true;
    final bool isBusy = status?.isBusy ?? false;
    final bool isSelected = _selectedRiderUid == uid;

    final dVehicle = (d['vehicleType'] as String?) ?? 'Bike';
    final dModel = (d['vehicleModel'] as String?) ?? 'Vehicle';
    final dPlate = (d['plateNumber'] as String?) ?? '';
    final dPhone = (d['phone'] as String?) ?? 'No Phone';
    final vInfo = VehicleCatalog.byKey(dVehicle);
    final driverName = _safeDriverName(d);

    final String originCity = (widget.booking['fromCity'] ?? 'Origin').toString();

    return InkWell(
      onTap: () {
        if (canSelect) {
          _selectDriver(d);
          onSelected?.call();
        } else if (isBusy) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$driverName is busy (${status?.busyText})'),
              backgroundColor: Colors.red.shade700,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$driverName has paused scheduled trips.'),
              backgroundColor: Colors.orange.shade800,
            ),
          );
        }
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFFFEF9C3)
              : (canSelect ? Colors.white : Colors.grey.shade50),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFF59E0B)
                : (status?.isOutOfCity == true && canSelect
                    ? Colors.amber.shade300
                    : (canSelect ? Colors.grey.shade300 : Colors.grey.shade200)),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: canSelect ? const Color(0xFFF3F4F6) : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Image.asset(
                vInfo.imageAsset,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Icon(
                  vInfo.fallbackIcon,
                  color: canSelect ? C.black : Colors.grey.shade600,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          driverName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: canSelect ? Colors.black87 : Colors.grey.shade600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: (status?.isOnline == true) ? const Color(0xFFDCFCE7) : Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          (status?.isOnline == true) ? 'ONLINE' : 'OFFLINE',
                          style: TextStyle(
                            color: (status?.isOnline == true) ? const Color(0xFF166534) : Colors.grey.shade700,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: (status?.hasWalletBalance == true) ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          (status?.hasWalletBalance == true) ? 'PKR ${status!.walletBalance}' : 'PKR 0 • NO BALANCE',
                          style: TextStyle(
                            color: (status?.hasWalletBalance == true) ? const Color(0xFF166534) : Colors.red.shade800,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      if (isSelected) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text('SELECTED', style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.phone, size: 11, color: Colors.grey.shade500),
                      const SizedBox(width: 3),
                      Text(
                        dPhone,
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(width: 6),
                      Text('•', style: TextStyle(color: Colors.grey.shade400)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${vInfo.shortName}: $dModel${dPlate.isNotEmpty ? " ($dPlate)" : ""}',
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on,
                        size: 12,
                        color: (status?.isOutOfCity == true) ? Colors.amber.shade800 : Colors.blue.shade700,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          status != null
                              ? '${status.cityLabel}${status.distKmFromOrigin != null ? " (${status.distKmFromOrigin!.toStringAsFixed(0)} km from $originCity)" : ""} • ${status.agoText}'
                              : 'GPS location pending',
                          style: TextStyle(
                            fontSize: 11,
                            color: (status?.isOutOfCity == true) ? Colors.amber.shade900 : Colors.black87,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (status?.location != null)
                        GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => AdminFleetMapScreen(focusDriverUid: uid)),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: Colors.blue.shade200),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.map_outlined, size: 11, color: Colors.blue.shade800),
                                const SizedBox(width: 3),
                                Text('Map', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.blue.shade800)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (status != null && status.lastAddress.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      status.lastAddress,
                      style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (isBusy) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.do_not_disturb_on, size: 12, color: Colors.red),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              status?.busyText ?? 'BUSY',
                              style: TextStyle(color: Colors.red.shade800, fontSize: 10, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (status != null && !status.isAvailableForScheduled) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.orange.shade200),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.pause_circle_filled, size: 12, color: Colors.orange),
                          SizedBox(width: 4),
                          Text(
                            'PAUSED by Driver',
                            style: TextStyle(color: Colors.orange, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ] else if (status?.isOutOfCity == true) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.amber.shade300),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 12, color: Colors.amber.shade900),
                          const SizedBox(width: 4),
                          Text(
                            'OUT OF CITY (${status!.distKmFromOrigin!.toStringAsFixed(0)} km away)',
                            style: TextStyle(color: Colors.amber.shade900, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: canSelect
                  ? Icon(
                      isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: isSelected ? const Color(0xFF10B981) : Colors.grey.shade400,
                      size: 20,
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Busy',
                        style: TextStyle(color: Colors.grey.shade700, fontSize: 9.5, fontWeight: FontWeight.bold),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVehicleFilterStrip(
    List<Map<String, dynamic>> approved, {
    void Function(void Function())? setExtraState,
  }) {
    void selectFilter(String key) {
      setExtraState?.call(() => _selectedVehicleFilter = key);
      setState(() => _selectedVehicleFilter = key);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildModalVehicleChip('All (${approved.length})', 'all', Icons.commute, onSelected: () => selectFilter('all')),
          ...VehicleCatalog.allVehicles.map((v) {
            final count = approved.where((d) => _matchesVehicle(d['vehicleType'] as String?, v.key)).length;
            return Padding(
              padding: const EdgeInsets.only(left: 6),
              child: _buildModalVehicleChip(
                '${v.shortName} ($count)',
                v.key,
                v.fallbackIcon,
                onSelected: () => selectFilter(v.key),
              ),
            );
          }),
        ],
      ),
    );
  }

  void _openDriverPicker(
    BuildContext context,
    List<Map<String, dynamic>> allApproved,
    Map<String, _DriverAssignStatus> statusMap,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 660),
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (context, setPickerState) {
            final vehicleFiltered = allApproved
                .where((d) => _matchesVehicle(d['vehicleType'] as String?, _selectedVehicleFilter))
                .toList();

            final searched = _sortDriversForBooking(
              vehicleFiltered.where((d) {
                if (_driverSearchQuery.isEmpty) return true;
                final rawName = (d['name'] ?? '').toString().toLowerCase();
                final phone = (d['phone'] ?? '').toString().toLowerCase();
                final vType = (d['vehicleType'] ?? '').toString().toLowerCase();
                final vModel = (d['vehicleModel'] ?? '').toString().toLowerCase();
                final plate = (d['plateNumber'] ?? '').toString().toLowerCase();
                final city = (d['lastCity'] ?? '').toString().toLowerCase();
                return rawName.contains(_driverSearchQuery) ||
                    phone.contains(_driverSearchQuery) ||
                    vType.contains(_driverSearchQuery) ||
                    vModel.contains(_driverSearchQuery) ||
                    plate.contains(_driverSearchQuery) ||
                    city.contains(_driverSearchQuery);
              }).toList(),
              statusMap,
            );

            return Container(
              height: MediaQuery.of(context).size.height * 0.80,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 6),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Select Approved Driver',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Trip: ${widget.booking["fromCity"]} ➔ ${widget.booking["toCity"]}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(modalCtx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: TextField(
                      controller: _driverSearchController,
                      autofocus: false,
                      decoration: InputDecoration(
                        hintText: 'Search by name, phone, city, or vehicle...',
                        hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                        prefixIcon: const Icon(Icons.search, size: 20, color: Colors.black54),
                        suffixIcon: _driverSearchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _driverSearchController.clear();
                                  setPickerState(() => _driverSearchQuery = '');
                                  setState(() => _driverSearchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      onChanged: (val) {
                        setPickerState(() => _driverSearchQuery = val.trim().toLowerCase());
                        setState(() => _driverSearchQuery = val.trim().toLowerCase());
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: _buildVehicleFilterStrip(allApproved, setExtraState: setPickerState),
                  ),
                  const Divider(height: 12),
                  Expanded(
                    child: searched.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.search_off_rounded, size: 48, color: Colors.grey.shade400),
                                const SizedBox(height: 8),
                                Text(
                                  _driverSearchQuery.isNotEmpty
                                      ? 'No drivers match "$_driverSearchQuery"'
                                      : 'No approved drivers with $_selectedVehicleFilter',
                                  style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            itemCount: searched.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 4),
                            itemBuilder: (context, idx) {
                              return _buildDriverTile(
                                searched[idx],
                                statusMap,
                                onSelected: () => Navigator.pop(modalCtx),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildModalVehicleChip(
    String label,
    String key,
    IconData icon, {
    VoidCallback? onSelected,
  }) {
    final isSelected = _selectedVehicleFilter == key;
    return ChoiceChip(
      avatar: Icon(icon, size: 14, color: isSelected ? C.black : Colors.black54),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
          color: isSelected ? C.black : Colors.black87,
        ),
      ),
      selected: isSelected,
      selectedColor: C.yellow,
      backgroundColor: C.grey,
      onSelected: (_) {
        if (onSelected != null) {
          onSelected();
        } else {
          setState(() => _selectedVehicleFilter = key);
        }
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _bookingsStream = _rideService.streamAllIntercityBookings();
    _onlineRidersStream = _rideService.streamOnlineRiderDetails();
    _allRidesStream = _rideService.streamAllRides();
    _ridersStream = _rideService.streamUsers(role: 'rider');

    _selectedRiderUid = widget.booking['riderId'];
    _driverNameController.text = widget.booking['riderName'] ?? '';
    _driverPhoneController.text = widget.booking['riderPhone'] ?? '';

    final existingFare = (widget.booking['fare'] as num?)?.toInt() ?? 0;
    final standardFare = (widget.booking['standardFare'] as num?)?.toInt() ?? 5000;
    _fareController.text = existingFare > 0 ? '$existingFare' : '$standardFare';

    final bookedVehicle = (widget.booking['vehicleType'] ?? widget.booking['vehicle'] ?? '').toString().trim();
    if (bookedVehicle.isEmpty) {
      _selectedVehicleFilter = 'all';
    } else {
      _selectedVehicleFilter = VehicleCatalog.normalizeKey(bookedVehicle);
    }
  }

  @override
  void dispose() {
    _driverNameController.dispose();
    _driverPhoneController.dispose();
    _fareController.dispose();
    _driverSearchController.dispose();
    super.dispose();
  }

  Future<void> _notifyDriverWhatsApp(String phone, String driverName) async {
    final clean = phone.replaceAll(RegExp(r'[^\d]'), '');
    final msg = 'Hello $driverName! You have been assigned an Intercity Trip on ShanGo.\n\n'
        '• Route: ${widget.booking["fromCity"]} ➔ ${widget.booking["toCity"]}\n'
        '• Date & Time: ${widget.booking["scheduledDate"] ?? widget.booking["departureDate"] ?? ""} ${widget.booking["scheduledTime"] ?? widget.booking["departureTime"] ?? ""}\n'
        '• Passenger: ${widget.booking["customerName"] ?? "Passenger"} (${widget.booking["customerPhone"] ?? ""})\n'
        '• Pickup: ${widget.booking["pickupAddress"] ?? ""}\n'
        '• Dropoff: ${widget.booking["dropAddress"] ?? ""}\n'
        '• Confirmed Fare: PKR ${_fareController.text.trim()}\n\n'
        'Please open your ShanGo Driver App under "My Scheduled Trips" to view live pickup location & navigation.';

    final uri = Uri.parse('https://wa.me/$clean?text=${Uri.encodeComponent(msg)}');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final originCoords = _resolveOriginCoords();

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Assign Approved Driver', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 6),
            Text(
              'Link driver to trip: ${widget.booking["fromCity"]} ➔ ${widget.booking["toCity"]}',
              style: const TextStyle(color: Colors.black54, fontSize: 13),
            ),
            const Divider(height: 18),

            StreamBuilder<List<Map<String, dynamic>>>(
              stream: _bookingsStream,
              builder: (context, bookingsSnapshot) {
                final allBookings = bookingsSnapshot.data ?? [];
                final Map<String, List<Map<String, dynamic>>> driverActiveTrips = {};
                for (final b in allBookings) {
                  final rId = b['riderId'] as String?;
                  final bId = b['id'] as String?;
                  final status = b['status'] as String?;
                  if (rId != null &&
                      rId.isNotEmpty &&
                      rId != 'admin_assigned' &&
                      bId != widget.bookingId &&
                      status != 'completed' &&
                      status != 'cancelled') {
                    driverActiveTrips.putIfAbsent(rId, () => []).add(b);
                  }
                }

                return StreamBuilder<List<OnlineRiderInfo>>(
                  stream: _onlineRidersStream,
                  builder: (context, onlineSnapshot) {
                    final Map<String, OnlineRiderInfo> onlineMap = {
                      for (final o in (onlineSnapshot.data ?? [])) o.uid: o,
                    };

                    return StreamBuilder<List<RideModel>>(
                      stream: _allRidesStream,
                      builder: (context, ridesSnapshot) {
                        final now = DateTime.now();
                        final Map<String, RideModel> activeLocalRides = {};
                        for (final r in (ridesSnapshot.data ?? [])) {
                          if (r.riderId != null &&
                              r.riderId!.isNotEmpty &&
                              (r.status == 'accepted' || r.status == 'in_progress') &&
                              now.difference(r.createdAt).inHours <= 6) {
                            activeLocalRides[r.riderId!] = r;
                          }
                        }

                        return StreamBuilder<List<Map<String, dynamic>>>(
                          stream: _ridersStream,
                          builder: (context, snapshot) {
                            final approved = (snapshot.data ?? [])
                                .where((r) => r['isApproved'] == true && r['isSuspended'] != true)
                                .toList();
                            if (approved.isEmpty) {
                              return const Text(
                                'No approved drivers registered yet. Enter details manually below.',
                                style: TextStyle(fontSize: 12, color: Colors.black54),
                              );
                            }

                            final Map<String, _DriverAssignStatus> statusMap = {
                              for (final d in approved)
                                if ((d['uid'] as String?) != null)
                                  d['uid'] as String: _evaluateDriverStatus(
                                    d,
                                    onlineMap,
                                    activeLocalRides,
                                    driverActiveTrips,
                                    originCoords,
                                  ),
                            };

                            final filteredApproved = _sortDriversForBooking(
                              approved.where((d) => _matchesVehicle(d['vehicleType'] as String?, _selectedVehicleFilter)).toList(),
                              statusMap,
                            );

                            Map<String, dynamic>? selectedDriver;
                            if (_selectedRiderUid != null) {
                              final matches = approved.where((d) => d['uid'] == _selectedRiderUid);
                              if (matches.isNotEmpty) {
                                selectedDriver = matches.first;
                              }
                            }
                            final selectedStatus = selectedDriver != null ? statusMap[selectedDriver['uid']] : null;

                            final searchMatches = filteredApproved.where((d) {
                              if (_driverSearchQuery.isEmpty) return true;
                              final rawName = (d['name'] ?? '').toString().toLowerCase();
                              final phone = (d['phone'] ?? '').toString().toLowerCase();
                              final vType = (d['vehicleType'] ?? '').toString().toLowerCase();
                              final vModel = (d['vehicleModel'] ?? '').toString().toLowerCase();
                              final plate = (d['plateNumber'] ?? '').toString().toLowerCase();
                              final city = (d['lastCity'] ?? '').toString().toLowerCase();
                              return rawName.contains(_driverSearchQuery) ||
                                  phone.contains(_driverSearchQuery) ||
                                  vType.contains(_driverSearchQuery) ||
                                  vModel.contains(_driverSearchQuery) ||
                                  plate.contains(_driverSearchQuery) ||
                                  city.contains(_driverSearchQuery);
                            }).toList();

                            return _buildDriverSelectorSection(
                              context: context,
                              approved: approved,
                              filteredApproved: filteredApproved,
                              searchMatches: searchMatches,
                              selectedDriver: selectedDriver,
                              selectedStatus: selectedStatus,
                              statusMap: statusMap,
                            );
                          },
                        );
                      },
                    );
                  },
                );
              },
            ),

            const SizedBox(height: 14),
            TextField(
              controller: _driverNameController,
              decoration: InputDecoration(
                labelText: 'Driver Name',
                prefixIcon: const Icon(Icons.person),
                filled: true,
                fillColor: C.grey,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _driverPhoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Driver Phone Number',
                prefixIcon: const Icon(Icons.phone),
                filled: true,
                fillColor: C.grey,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _fareController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Final Confirmed Fare (PKR)',
                hintText: 'Set final City-to-City amount',
                prefixIcon: const Icon(Icons.attach_money),
                filled: true,
                fillColor: C.grey,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 18),

            if (_saving)
              const Center(child: CircularProgressIndicator(color: C.yellow))
            else
              Column(
                children: [
                  PrimaryButton(
                    'Confirm Assignment & Link',
                    onTap: () => _handleConfirmAssignment(context),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF25D366),
                      side: const BorderSide(color: Color(0xFF25D366), width: 1.2),
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.chat, size: 18),
                    label: const Text('Send Trip Details on WhatsApp', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                    onPressed: () {
                      if (_driverPhoneController.text.trim().isNotEmpty) {
                        _notifyDriverWhatsApp(_driverPhoneController.text.trim(), _driverNameController.text.trim());
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter driver phone number first.')));
                      }
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDriverSelectorSection({
    required BuildContext context,
    required List<Map<String, dynamic>> approved,
    required List<Map<String, dynamic>> filteredApproved,
    required List<Map<String, dynamic>> searchMatches,
    required Map<String, dynamic>? selectedDriver,
    required _DriverAssignStatus? selectedStatus,
    required Map<String, _DriverAssignStatus> statusMap,
  }) {
    final selectedVInfo = selectedDriver != null ? VehicleCatalog.byKey(selectedDriver['vehicleType'] as String?) : null;
    final String originCity = (widget.booking['fromCity'] ?? 'Origin').toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.tune, size: 16, color: Colors.black54),
            const SizedBox(width: 6),
            const Text('Filter By Vehicle Type:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            if (widget.booking['vehicleType'] != null) ...[
  const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Text(
                    'Req: ${widget.booking['vehicleType']}',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        _buildVehicleFilterStrip(approved),
        const SizedBox(height: 12),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Search & Select Driver (Live GPS):',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            if (selectedDriver != null)
              TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(50, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  setState(() {
                    _selectedRiderUid = null;
                    _driverNameController.clear();
                    _driverPhoneController.clear();
                  });
                },
                child: const Text('Clear Selection', style: TextStyle(fontSize: 11.5, color: Colors.red)),
              ),
          ],
        ),
        const SizedBox(height: 6),

        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: TextField(
            controller: _driverSearchController,
            decoration: InputDecoration(
              hintText: 'Search driver by name, phone, city, or vehicle...',
              hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
              prefixIcon: const Icon(Icons.search, size: 20, color: Colors.black54),
              suffixIcon: _driverSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18, color: Colors.black54),
                      onPressed: () {
                        _driverSearchController.clear();
                        setState(() => _driverSearchQuery = '');
                      },
                    )
                  : null,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            onChanged: (val) => setState(() => _driverSearchQuery = val.trim().toLowerCase()),
          ),
        ),

        if (_driverSearchQuery.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 240),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade300),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: searchMatches.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: Text(
                        'No drivers found matching "$_driverSearchQuery"',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(8),
                    itemCount: searchMatches.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, idx) => _buildDriverTile(searchMatches[idx], statusMap),
                  ),
          ),
        ],

        const SizedBox(height: 10),

        InkWell(
          onTap: () => _openDriverPicker(context, approved, statusMap),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: selectedDriver != null ? const Color(0xFFFEF9C3) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selectedDriver != null ? const Color(0xFFF59E0B) : Colors.grey.shade300,
                width: selectedDriver != null ? 1.4 : 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: selectedDriver != null ? Colors.white : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: selectedVInfo != null
                      ? Image.asset(
                          selectedVInfo.imageAsset,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Icon(selectedVInfo.fallbackIcon, color: C.black, size: 20),
                        )
                      : const Icon(Icons.person_search_rounded, color: Colors.black54, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: selectedDriver == null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Choose an Approved Driver (${filteredApproved.length})',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: Colors.black87),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tap to view all drivers with live GPS & trip status',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _safeDriverName(selectedDriver),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Colors.black87),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDCFCE7),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFBBF7D0)),
                                  ),
                                  child: const Text('SELECTED', style: TextStyle(color: Color(0xFF166534), fontSize: 9, fontWeight: FontWeight.w900)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${selectedDriver['phone'] ?? 'No Phone'} • ${selectedVInfo?.shortName ?? 'Bike'}: ${selectedDriver['vehicleModel'] ?? ''}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (selectedStatus != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                '${selectedStatus.isOnline ? "ONLINE" : "OFFLINE"} • ${selectedStatus.cityLabel}${selectedStatus.distKmFromOrigin != null ? " (${selectedStatus.distKmFromOrigin!.toStringAsFixed(0)} km from $originCity)" : ""} • ${selectedStatus.agoText}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: selectedStatus.isOutOfCity ? Colors.amber.shade900 : Colors.blue.shade800,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                ),
    const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: selectedDriver != null ? Colors.amber.shade200 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        selectedDriver != null ? 'Change' : 'Select',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: selectedDriver != null ? Colors.amber.shade900 : Colors.black87,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down,
                        size: 18,
                        color: selectedDriver != null ? Colors.amber.shade900 : Colors.black87,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        if (selectedStatus != null && selectedStatus.isBusy)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, size: 16, color: Colors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Driver is currently busy (${selectedStatus.busyText}). Choose another available driver.',
                    style: TextStyle(color: Colors.red.shade800, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          )
        else if (selectedStatus != null && selectedStatus.isOutOfCity)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.shade300),
            ),
            child: Row(
              children: [
                Icon(Icons.wrong_location_outlined, size: 16, color: Colors.amber.shade900),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Out of City Alert: Driver is in ${selectedStatus.cityLabel} (~${selectedStatus.distKmFromOrigin!.toStringAsFixed(0)} km from $originCity). Confirm with driver before assigning.',
                    style: TextStyle(color: Colors.amber.shade900, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        if (selectedStatus != null && !selectedStatus.hasWalletBalance)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.red.shade300),
            ),
            child: Row(
              children: [
                Icon(Icons.account_balance_wallet_rounded, size: 16, color: Colors.red.shade800),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'No Balance Warning: This driver has PKR 0 in their account. Please recharge their wallet or confirm before assigning this City-to-City ride.',
                    style: TextStyle(color: Colors.red.shade900, fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _handleConfirmAssignment(BuildContext context) async {
    if (_driverNameController.text.trim().isEmpty || _driverPhoneController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter driver name and phone number.')),
      );
      return;
    }

    final fareVal = int.tryParse(_fareController.text.trim());
    if (fareVal == null || fareVal <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please set a valid Final Confirmed Fare (PKR > 0).')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final driverName = _driverNameController.text.trim();
      final driverPhone = _driverPhoneController.text.trim();

      String? vehicleModel;
      String? plateNumber;
      if (_selectedRiderUid != null && _selectedRiderUid!.isNotEmpty) {
        final doc = await FirebaseFirestore.instance.collection('users').doc(_selectedRiderUid).get();
        final data = doc.data();
        if (data != null) {
          vehicleModel = data['vehicleModel'] as String?;
          plateNumber = data['plateNumber'] as String?;
        }
      }

      await _rideService.assignDriverToIntercityBooking(
        bookingId: widget.bookingId,
        riderId: _selectedRiderUid ?? 'admin_assigned',
        riderName: driverName,
        riderPhone: driverPhone,
        vehicleModel: vehicleModel,
        plateNumber: plateNumber,
        confirmedFare: fareVal,
      );

      final String routeFrom = widget.booking["fromCity"] ?? "City";
      final String routeTo = widget.booking["toCity"] ?? "City";
      final String dateStr = widget.booking["scheduledDate"] ?? widget.booking["departureDate"] ?? "";
      final String timeStr = widget.booking["scheduledTime"] ?? widget.booking["departureTime"] ?? "";
      final String? passengerUid = widget.booking["customerId"] ?? widget.booking["userId"];
      final String? passengerName = widget.booking["customerName"];
      final String? passengerPhone = widget.booking["customerPhone"];

      if (_selectedRiderUid != null && _selectedRiderUid!.isNotEmpty && _selectedRiderUid != 'admin_assigned') {
        await NotificationService().notifyDriverTripAssigned(
          driverUid: _selectedRiderUid!,
          bookingId: widget.bookingId,
          fromCity: routeFrom,
          toCity: routeTo,
          date: dateStr.isNotEmpty ? dateStr : 'Upcoming Date',
          time: timeStr.isNotEmpty ? timeStr : 'Scheduled Time',
          fare: fareVal,
          commissionPercent: 15.0,
          customerName: passengerName,
          customerPhone: passengerPhone,
        );
      }

      if (passengerUid != null && passengerUid.isNotEmpty) {
        await NotificationService().notifyPassengerTripConfirmed(
          passengerUid: passengerUid,
          bookingId: widget.bookingId,
          fromCity: routeFrom,
          toCity: routeTo,
          driverName: driverName,
          driverPhone: driverPhone,
          fare: fareVal,
        );
      }

      widget.onAssigned();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Trip assigned to $driverName at PKR $fareVal! Notifications sent.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
