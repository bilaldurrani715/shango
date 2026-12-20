import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/vehicle_catalog.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/ride_service.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/account_switch_dialog.dart';
import 'auth.dart';
import 'shell.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ride history')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.history_toggle_off, size: 70, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('No Ride History', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'Please sign in to view your past and active rides.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 24),
              PrimaryButton('Login / Sign Up', onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
              }),
            ],
          ),
        ),
      );
    }

    final rideService = RideService();

    return Scaffold(
      appBar: AppBar(title: const Text('Ride history')),
      body: StreamBuilder<List<RideModel>>(
        stream: rideService.streamUserRides(uid: user.uid, isRider: isRider.value),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: C.yellow));
          }

          final rides = snapshot.data ?? [];
          if (rides.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.directions_car_outlined, size: 64, color: Colors.grey.shade400),
                    const SizedBox(height: 16),
                    const Text(
                      'No Rides Yet',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isRider.value
                          ? 'Your accepted and completed trips will appear here.'
                          : 'Your booked rides and trip receipts will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rides.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) {
              final r = rides[i];
              final isCompleted = r.status == 'completed';
              final isCancelled = r.status == 'cancelled';
              final statusColor = isCompleted
                  ? Colors.green.shade700
                  : isCancelled
                      ? Colors.red.shade700
                      : C.black;
              final statusBg = isCompleted
                  ? Colors.green.shade50
                  : isCancelled
                      ? Colors.red.shade50
                      : C.yellow;

              final dateStr =
                  '${r.createdAt.day}/${r.createdAt.month}/${r.createdAt.year}  ${r.createdAt.hour.toString().padLeft(2, '0')}:${r.createdAt.minute.toString().padLeft(2, '0')}';

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: C.grey,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(dateStr, style: const TextStyle(color: Colors.black54, fontSize: 12, fontWeight: FontWeight.w600)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(20)),
                          child: Text(
                            r.status.toUpperCase(),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: statusColor),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.circle, color: Colors.green, size: 10),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            r.pickupAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.square, color: C.yellow, size: 10),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            r.dropAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Distance: ${LocationService.formatDistance(r.distanceKm * 1000)}',
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                        Text(
                          'PKR ${r.estimatedFare.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: C.black),
                        ),
                      ],
                    ),
                    if (r.rating != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.star, color: Colors.amber, size: 16),
                            const SizedBox(width: 4),
                            Text(
                              r.rating!.toStringAsFixed(1),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                            if (r.reviewMessage != null && r.reviewMessage!.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '"${r.reviewMessage}"',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey.shade800),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final AuthService _authService = AuthService();
  late TextEditingController _nameController;
  late TextEditingController _phoneController;
  late TextEditingController _emailController;
  late TextEditingController _vehicleModelController;
  late TextEditingController _plateController;
  String _vehicleType = 'Bike';
  String _savedVehicleType = 'Bike';
  String _savedVehicleModel = '';
  String _savedPlate = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    _nameController = TextEditingController(text: user?.displayName ?? '');
    _emailController = TextEditingController(text: user?.email ?? '');
    _phoneController = TextEditingController(text: user?.phoneNumber ?? '');
    _vehicleModelController = TextEditingController(text: '');
    _plateController = TextEditingController(text: '');

    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
        if (doc.exists) {
          final data = doc.data()!;
          if (mounted) {
            setState(() {
              if (data['name'] != null && data['name'].toString().isNotEmpty) {
                _nameController.text = data['name'];
              }
              if (data['phone'] != null && data['phone'].toString().isNotEmpty) {
                _phoneController.text = data['phone'];
              }
              if (data['vehicleModel'] != null) {
                _vehicleModelController.text = data['vehicleModel'].toString();
                _savedVehicleModel = data['vehicleModel'].toString();
              }
              if (data['plateNumber'] != null) {
                _plateController.text = data['plateNumber'].toString();
                _savedPlate = data['plateNumber'].toString();
              }
              if (data['vehicleType'] != null) {
                _vehicleType = VehicleCatalog.normalizeKey(data['vehicleType'].toString());
                _savedVehicleType = _vehicleType;
              }
            });
          }
        }
      } catch (e) {
        debugPrint('Error loading profile: $e');
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _vehicleModelController.dispose();
    _plateController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: C.yellow))
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Center(
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 46,
                        backgroundColor: user != null ? C.yellow : Colors.grey.shade300,
                        child: Icon(
                          user != null ? Icons.person : Icons.person_outline,
                          size: 52,
                          color: C.black,
                        ),
                      ),
                      if (user == null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10)),
                          child: const Text('Guest', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                if (user == null) ...[
                  const Center(
                    child: Text('Guest Account', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'You are browsing as a guest. Sign in to request rides with live driver tracking, save addresses, and earn as a rider.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 28),
                  PrimaryButton('Login / Create Account', onTap: () {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
                  }),
                ] else ...[
                  if (isRider.value) ...[
                    _buildDriverWalletSection(user.uid),
                    const SizedBox(height: 20),
                  ],
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: 'Name', prefixIcon: Icon(Icons.person)),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _emailController,
                    readOnly: true,
                    decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email)),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _phoneController,
                    decoration: const InputDecoration(labelText: 'Phone', prefixIcon: Icon(Icons.phone)),
                  ),
                  const SizedBox(height: 20),

                  // Account Type & Role Switch Box
                  StreamBuilder<Map<String, dynamic>?>(
                    stream: _authService.streamUserProfile(user.uid),
                    builder: (context, snapshot) {
                      final data = snapshot.data ?? {};
                      final role = (data['role'] as String?) ?? 'customer';
                      final isRiderRole = role == 'rider';
                      final switchReq = data['switchRequest'] as Map<String, dynamic>?;
                      final isPending = switchReq != null && switchReq['status'] == 'pending';
                      final targetRole = switchReq?['requestedRole'] as String?;

                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F7F7),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: isRiderRole ? C.black : C.yellow,
                                  child: Icon(
                                    isRiderRole ? Icons.two_wheeler : Icons.person,
                                    size: 20,
                                    color: isRiderRole ? C.yellow : C.black,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Account Role: ${isRiderRole ? "Driver / Rider" : "Passenger"}',
                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                      ),
                                      const Text(
                                        'Single account type per Gmail address',
                                        style: TextStyle(fontSize: 11, color: Colors.black54),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (isPending) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF9E6),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.amber.shade400),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.hourglass_top, color: Color(0xFFB78103), size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Switch to ${targetRole == 'rider' ? 'Driver' : 'Passenger'} Pending Admin Approval',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF7A5500)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: C.black,
                                side: const BorderSide(color: C.black, width: 1.2),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                minimumSize: const Size(double.infinity, 42),
                              ),
                              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                              label: Text(
                                isPending ? 'View / Manage Switch Request' : 'Switch Account Type (Admin Approval)',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                              onPressed: () => AccountSwitchDialog.show(context, uid: user.uid),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  if (isRider.value) ...[
                    const SizedBox(height: 24),
                    const Text('Vehicle info', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                    const SizedBox(height: 4),
                    Text(
                      'Vehicle updates require Admin approval before taking effect.',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 10),
                    StreamBuilder<DocumentSnapshot>(
                      stream: FirebaseFirestore.instance.collection('users').doc(user.uid).snapshots(),
                      builder: (context, snap) {
                        final uData = (snap.data?.data() as Map<String, dynamic>?) ?? {};
                        final approvedType = VehicleCatalog.normalizeKey(uData['vehicleType']?.toString() ?? _savedVehicleType);
                        final approvedModel = (uData['vehicleModel'] ?? _savedVehicleModel).toString();
                        final approvedPlate = (uData['plateNumber'] ?? _savedPlate).toString();
                        final vReq = uData['vehicleChangeRequest'] as Map<String, dynamic>?;
                        final reqStatus = vReq?['status']?.toString();

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFBBF7D0)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.verified_rounded, color: Color(0xFF166534), size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Approved Vehicle: ${VehicleCatalog.displayNameFor(approvedType)}'
                                      '${approvedModel.isNotEmpty ? " • $approvedModel" : ""}'
                                      '${approvedPlate.isNotEmpty ? " ($approvedPlate)" : ""}',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF166534)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (reqStatus == 'pending' && vReq != null) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: C.yellow, width: 1.4),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.hourglass_top_rounded, size: 17, color: Colors.amber.shade900),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Pending Admin Approval',
                                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Colors.amber.shade900),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Requested: ${VehicleCatalog.displayNameFor(vReq["requestedVehicleType"]?.toString())}'
                                      ' • ${vReq["requestedVehicleModel"] ?? ""}'
                                      ' (${vReq["requestedPlateNumber"] ?? ""})',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black87),
                                    ),
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () => _authService.cancelVehicleChangeRequest(user.uid),
                                        child: const Text(
                                          'Cancel Request',
                                          style: TextStyle(color: Colors.red, fontSize: 11.5, fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (reqStatus == 'rejected' && vReq != null) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.red.shade200),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.error_outline, color: Colors.red, size: 17),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Last vehicle request declined: ${vReq["rejectionReason"] ?? "Declined by Admin"}',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.red.shade800),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: VehicleCatalog.normalizeKey(_vehicleType),
                      decoration: const InputDecoration(labelText: 'Vehicle type', prefixIcon: Icon(Icons.commute)),
                      items: VehicleCatalog.driverVehicleOptions
                          .map(
                            (v) => DropdownMenuItem(
                              value: v.key,
                              child: Row(
                                children: [
                                  Image.asset(
                                    v.imageAsset,
                                    width: 24,
                                    height: 24,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => Icon(v.fallbackIcon, size: 18),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(v.displayName),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _vehicleType = v ?? 'Bike'),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _vehicleModelController,
                      decoration: const InputDecoration(labelText: 'Model', prefixIcon: Icon(Icons.electric_moped)),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _plateController,
                      decoration: const InputDecoration(labelText: 'Plate number', prefixIcon: Icon(Icons.badge)),
                    ),
                  ],
                  const SizedBox(height: 28),
                  PrimaryButton('Save Profile', onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final newName = _nameController.text.trim();
                      final newPhone = _phoneController.text.trim();

                      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
                        'name': newName,
                        'phone': newPhone,
                      }, SetOptions(merge: true));

                      if (isRider.value) {
                        final docSnap = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
                        final liveData = docSnap.data() ?? {};
                        final curType = VehicleCatalog.normalizeKey(liveData['vehicleType']?.toString() ?? _savedVehicleType);
                        final curModel = (liveData['vehicleModel'] ?? _savedVehicleModel).toString().trim();
                        final curPlate = (liveData['plateNumber'] ?? _savedPlate).toString().trim();

                        final reqType = VehicleCatalog.normalizeKey(_vehicleType);
                        final reqModel = _vehicleModelController.text.trim();
                        final reqPlate = _plateController.text.trim();

                        final vehicleChanged = reqType != curType || reqModel != curModel || reqPlate != curPlate;
                        if (vehicleChanged) {
                          if (reqModel.isEmpty || reqPlate.isEmpty) {
                            if (mounted) {
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text('Please enter both vehicle model and plate number for Admin approval.'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                            return;
                          }

                          await _authService.submitVehicleChangeRequest(
                            uid: user.uid,
                            requestedVehicleType: reqType,
                            requestedVehicleModel: reqModel,
                            requestedPlateNumber: reqPlate,
                          );
                          await NotificationService().notifyAdminVehicleChangeRequest(
                            driverName: newName.isEmpty ? 'Driver' : newName,
                            driverPhone: newPhone,
                            oldVehicle: '${VehicleCatalog.displayNameFor(curType)} $curModel ($curPlate)',
                            newVehicle: '${VehicleCatalog.displayNameFor(reqType)} $reqModel ($reqPlate)',
                            uid: user.uid,
                          );

                          if (mounted) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Vehicle change request sent to Admin! Details will update once approved.'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                          return;
                        }
                      }

                      if (mounted) {
                        messenger.showSnackBar(const SnackBar(content: Text('Profile saved successfully!')));
                      }
                    } catch (e) {
                      if (mounted) {
                        messenger.showSnackBar(SnackBar(content: Text('Error saving: $e'), backgroundColor: Colors.red));
                      }
                    }
                  }),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    'Logout',
                    bg: C.black,
                    fg: C.white,
                    onTap: () async {
                      final nav = Navigator.of(context);
                      await _authService.signOut();
                      if (mounted) {
                        nav.pushAndRemoveUntil(
                          MaterialPageRoute(builder: (_) => const HomeShell()),
                          (r) => false,
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.red,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.delete_forever_rounded, color: Colors.red, size: 20),
                    label: const Text(
                      'Delete Account & Data',
                      style: TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    onPressed: () => _showDeleteAccountDialog(context),
                  ),
                ],
              ],
            ),
    );
  }

  Future<void> _showDeleteAccountDialog(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Text('Delete Account', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ),
          ],
        ),
        content: const Text(
          'Are you sure you want to permanently delete your ShanGo account?\n\n'
          'This action cannot be undone. All your profile information, ride records, and personal data will be completely deleted.',
          style: TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Permanently', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _executeAccountDeletion();
    }
  }

  Future<void> _executeAccountDeletion() async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    // Show loading progress modal
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.red),
                SizedBox(width: 18),
                Text('Deleting account & data...', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      await _authService.deleteAccount();
      if (mounted) {
        nav.pop(); // Dismiss loading dialog
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Your account and all associated data have been permanently deleted.'),
            backgroundColor: Colors.black87,
          ),
        );
        nav.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const HomeShell()),
          (r) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        nav.pop(); // Dismiss loading dialog
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Account Deletion Notice', style: TextStyle(fontWeight: FontWeight.bold)),
            content: Text(e.toString()),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }
    }
  }

  Widget _buildDriverWalletSection(String uid) {
    final rideService = RideService();
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
      builder: (context, userSnap) {
        final uData = (userSnap.data?.data() as Map<String, dynamic>?) ?? {};
        final int balance = ((uData['walletBalance'] as num?)?.toDouble() ?? 0.0).round();
        final bool hasBalance = balance > 0;

        return StreamBuilder<Map<String, dynamic>>(
          stream: rideService.streamLocalPricing(),
          builder: (context, pricingSnap) {
            final commPercent = (pricingSnap.data?['commissionPercent'] as num?)?.toDouble() ?? 15.0;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: hasBalance ? C.black : const Color(0xFF7F1D1D),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: hasBalance ? C.yellow : Colors.red.shade300,
                      width: 1.6,
                    ),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3)),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.account_balance_wallet_rounded, color: C.yellow, size: 22),
                              SizedBox(width: 8),
                              Text(
                                'Driver Wallet Balance',
                                style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: hasBalance ? const Color(0xFF166534) : Colors.red.shade600,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              hasBalance ? 'ACTIVE FOR RIDES' : 'RECHARGE REQUIRED',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'PKR $balance',
                        style: const TextStyle(color: C.yellow, fontSize: 30, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hasBalance
                            ? '${commPercent.toInt()}% platform fee is deducted automatically per completed ride.'
                            : 'Charge your account to receive passenger ride requests.',
                        style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.3),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: C.yellow,
                            foregroundColor: C.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.add_card_rounded, size: 19),
                          label: const Text(
                            'Charge Account / Add Amount',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                          ),
                          onPressed: () => _showChargeAccountSheet(context, uid),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                StreamBuilder<List<Map<String, dynamic>>>(
                  stream: rideService.streamDriverWalletTransactions(uid, limit: 5),
                  builder: (context, txSnap) {
                    final txs = txSnap.data ?? [];
                    if (txs.isEmpty) return const SizedBox.shrink();
                    return InkWell(
                      onTap: () => _showAllWalletActivitySheet(context, uid),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Recent Wallet Activity',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: C.black),
                                ),
                                Row(
                                  children: [
                                    Text(
                                      'See All',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.amber.shade900,
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded, size: 16, color: Colors.amber.shade900),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ...txs.map((tx) {
                              final isCredit = tx['type'] == 'credit' ||
                                  (tx['type'] == 'set_balance' &&
                                      ((tx['balanceAfter'] as num?) ?? 0) >= ((tx['balanceBefore'] as num?) ?? 0));
                              final amt = (tx['amount'] as num?)?.toInt() ?? 0;
                              final note = (tx['note'] ?? (isCredit ? 'Wallet recharge' : 'Ride fee deduction')).toString();
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Icon(
                                      isCredit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                      size: 15,
                                      color: isCredit ? Colors.green.shade700 : Colors.red.shade700,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        note,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${tx["type"] == "set_balance" ? "Set " : (isCredit ? "+" : "-")}PKR $amt',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w900,
                                        color: isCredit ? Colors.green.shade800 : Colors.red.shade800,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAllWalletActivitySheet(BuildContext context, String uid) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 600),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (modalCtx) {
        return SizedBox(
          height: MediaQuery.of(modalCtx).size.height * 0.78,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.receipt_long_rounded, color: C.black, size: 22),
                        SizedBox(width: 8),
                        Text(
                          'All Wallet Activity',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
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
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: RideService().streamDriverWalletTransactions(uid, limit: 200),
                  builder: (ctx, snap) {
                    if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
                      return const Center(child: CircularProgressIndicator(color: C.yellow));
                    }
                    final allTxs = snap.data ?? [];
                    if (allTxs.isEmpty) {
                      return Center(
                        child: Text(
                          'No wallet transactions yet.',
                          style: TextStyle(color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                        ),
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: allTxs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, index) {
                        final tx = allTxs[index];
                        final isCredit = tx['type'] == 'credit' ||
                            (tx['type'] == 'set_balance' &&
                                ((tx['balanceAfter'] as num?) ?? 0) >= ((tx['balanceBefore'] as num?) ?? 0));
                        final amt = (tx['amount'] as num?)?.toInt() ?? 0;
                        final balAfter = (tx['balanceAfter'] as num?)?.toInt();
                        final note = (tx['note'] ?? (isCredit ? 'Wallet recharge' : 'Ride fee deduction')).toString();
                        final dt = (tx['createdAt'] as Timestamp?)?.toDate();
                        final dateStr = dt == null
                            ? ''
                            : '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
                                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: isCredit ? Colors.green.shade50 : Colors.red.shade50,
                                child: Icon(
                                  isCredit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                  size: 18,
                                  color: isCredit ? Colors.green.shade700 : Colors.red.shade700,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      note,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (dateStr.isNotEmpty) dateStr,
                                        if (balAfter != null) 'Bal: PKR $balAfter',
                                      ].join(' • '),
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${tx["type"] == "set_balance" ? "Set " : (isCredit ? "+" : "-")}PKR $amt',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                  color: isCredit ? Colors.green.shade800 : Colors.red.shade800,
                                ),
                              ),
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
        );
      },
    );
  }

  void _showChargeAccountSheet(BuildContext context, String uid) {
    final amountCtrl = TextEditingController(text: '1000');
    String selectedMethod = 'manual'; // 'manual' | 'easypaisa' | 'jazzcash'

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (modalCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: SingleChildScrollView(
              child: StreamBuilder<Map<String, dynamic>>(
                stream: RideService().streamAdminContactInfo(),
                builder: (context, contactSnap) {
                  final adminPhone = (contactSnap.data?['adminPhone'] as String?) ?? '+923451234567';
                  final adminWhatsApp = (contactSnap.data?['adminWhatsApp'] as String?) ?? adminPhone;

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Charge Driver Account',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(modalCtx),
                          ),
                        ],
                      ),
                      const Text(
                        'Select a payment method to add balance to your wallet:',
                        style: TextStyle(fontSize: 12.5, color: Colors.black54),
                      ),
                      const SizedBox(height: 14),

                      // 1. Manual Payment to Admin (Active Now)
                      _buildMethodOptionCard(
                        selected: selectedMethod == 'manual',
                        title: 'Manual (Pay Admin)',
                        subtitle: 'Give payment to Admin — Admin sets balance on your account',
                        badgeText: 'AVAILABLE NOW',
                        badgeColor: const Color(0xFF166534),
                        badgeBg: const Color(0xFFDCFCE7),
                        icon: Icons.handshake_rounded,
                        onTap: () => setSheetState(() => selectedMethod = 'manual'),
                      ),
                      const SizedBox(height: 10),

                      // 2. Easypaisa (Future Auto Integration)
                      _buildMethodOptionCard(
                        selected: selectedMethod == 'easypaisa',
                        title: 'Easypaisa Auto-Topup',
                        subtitle: 'Instant automatic wallet credit via Easypaisa',
                        badgeText: 'COMING SOON',
                        badgeColor: Colors.amber.shade900,
                        badgeBg: Colors.amber.shade100,
                        icon: Icons.account_balance_wallet_outlined,
                        onTap: () => setSheetState(() => selectedMethod = 'easypaisa'),
                      ),
                      const SizedBox(height: 10),

                      // 3. JazzCash (Future Auto Integration)
                      _buildMethodOptionCard(
                        selected: selectedMethod == 'jazzcash',
                        title: 'JazzCash Auto-Topup',
                        subtitle: 'Instant automatic wallet credit via JazzCash',
                        badgeText: 'COMING SOON',
                        badgeColor: Colors.amber.shade900,
                        badgeBg: Colors.amber.shade100,
                        icon: Icons.payments_outlined,
                        onTap: () => setSheetState(() => selectedMethod = 'jazzcash'),
                      ),
                      const SizedBox(height: 16),

                      if (selectedMethod != 'manual')
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: C.yellow, width: 1.4),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, color: Colors.amber.shade900),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${selectedMethod == "easypaisa" ? "Easypaisa" : "JazzCash"} automatic wallet integration will be enabled soon. For now, please select "Manual (Pay Admin)" so Admin can credit your wallet.',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        const Text(
                          'Recharge Amount (PKR)',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [500, 1000, 2000, 5000].map((amt) {
                            return ActionChip(
                              label: Text('PKR $amt', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                              backgroundColor: C.grey,
                              onPressed: () => setSheetState(() => amountCtrl.text = '$amt'),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: amountCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Amount Paid / Requested (PKR)',
                            prefixIcon: const Icon(Icons.payments_rounded),
                            filled: true,
                            fillColor: C.grey,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                        const SizedBox(height: 14),
                        PrimaryButton(
                          'Notify Admin to Credit Balance',
                          onTap: () async {
                            final messenger = ScaffoldMessenger.of(this.context);
                            final reqAmt = int.tryParse(amountCtrl.text.trim()) ?? 0;
                            final driverName = _nameController.text.trim().isEmpty ? 'Driver' : _nameController.text.trim();
                            final driverPhone = _phoneController.text.trim();

                            await NotificationService().notifyAdminWalletManualRequest(
                              driverUid: uid,
                              driverName: driverName,
                              driverPhone: driverPhone,
                              requestedAmount: reqAmt > 0 ? reqAmt : null,
                            );
                            if (modalCtx.mounted) Navigator.pop(modalCtx);
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Admin notified! Your wallet balance will update once Admin sets the amount.'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF25D366),
                            side: const BorderSide(color: Color(0xFF25D366), width: 1.2),
                            minimumSize: const Size(double.infinity, 46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          label: const Text('Contact Admin on WhatsApp', style: TextStyle(fontWeight: FontWeight.w800)),
                          onPressed: () async {
                            final clean = adminWhatsApp.replaceAll(RegExp(r'[^\d]'), '');
                            final driverName = _nameController.text.trim().isEmpty ? 'Driver' : _nameController.text.trim();
                            final msg = 'Assalam-o-Alaikum Admin, please recharge PKR ${amountCtrl.text.trim()} to my ShanGo Driver Wallet ($driverName • ${_phoneController.text.trim()}).';
                            final uri = Uri.parse('https://wa.me/$clean?text=${Uri.encodeComponent(msg)}');
                            if (await canLaunchUrl(uri)) {
                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                            }
                          },
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMethodOptionCard({
    required bool selected,
    required String title,
    required String subtitle,
    required String badgeText,
    required Color badgeColor,
    required Color badgeBg,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? C.yellow.withValues(alpha: 0.16) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? C.black : Colors.grey.shade300,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: selected ? C.black : C.grey,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: selected ? C.yellow : C.black, size: 20),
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
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: badgeColor),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                ],
              ),
            ),
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: selected ? C.black : Colors.grey.shade400,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
