import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import '../models/vehicle_catalog.dart';
import 'location_service.dart';

class RideModel {
  final String id;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String? riderId;
  final String? riderName;
  final String? riderPhone;
  final String? requestedVehicleType;
  final String? vehicleType;
  final String? vehicleModel;
  final String? plateNumber;
  final String pickupAddress;
  final String dropAddress;
  final LatLng pickupLocation;
  final LatLng dropLocation;
  final LatLng? riderLocation;
  final double estimatedFare;
  final double distanceKm;
  final String status; // 'requested', 'accepted', 'in_progress', 'completed', 'cancelled'
  final double? rating;
  final String? reviewMessage;
  final DateTime? reviewedAt;
  final DateTime createdAt;

  RideModel({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    this.riderId,
    this.riderName,
    this.riderPhone,
    this.requestedVehicleType,
    this.vehicleType,
    this.vehicleModel,
    this.plateNumber,
    required this.pickupAddress,
    required this.dropAddress,
    required this.pickupLocation,
    required this.dropLocation,
    this.riderLocation,
    required this.estimatedFare,
    required this.distanceKm,
    required this.status,
    this.rating,
    this.reviewMessage,
    this.reviewedAt,
    required this.createdAt,
  });

  factory RideModel.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return RideModel(
      id: doc.id,
      customerId: data['customerId'] ?? '',
      customerName: data['customerName'] ?? 'Customer',
      customerPhone: data['customerPhone'] ?? '',
      riderId: data['riderId'],
      riderName: data['riderName'],
      riderPhone: data['riderPhone'],
      requestedVehicleType: data['requestedVehicleType'],
      vehicleType: data['vehicleType'],
      vehicleModel: data['vehicleModel'],
      plateNumber: data['plateNumber'],
      pickupAddress: data['pickupAddress'] ?? '',
      dropAddress: data['dropAddress'] ?? '',
      pickupLocation: LatLng(
        (data['pickupLat'] as num?)?.toDouble() ?? 32.9861,
        (data['pickupLng'] as num?)?.toDouble() ?? 70.6042,
      ),
      dropLocation: LatLng(
        (data['dropLat'] as num?)?.toDouble() ?? 32.9900,
        (data['dropLng'] as num?)?.toDouble() ?? 70.6100,
      ),
      riderLocation: (data['riderLat'] != null && data['riderLng'] != null)
          ? LatLng((data['riderLat'] as num).toDouble(), (data['riderLng'] as num).toDouble())
          : null,
      estimatedFare: (data['estimatedFare'] as num?)?.toDouble() ?? 300.0,
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ?? 2.0,
      status: data['status'] ?? 'requested',
      rating: (data['rating'] as num?)?.toDouble(),
      reviewMessage: data['reviewMessage'],
      reviewedAt: (data['reviewedAt'] as Timestamp?)?.toDate(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'riderId': riderId,
      'riderName': riderName,
      'riderPhone': riderPhone,
      'requestedVehicleType': requestedVehicleType,
      'vehicleType': vehicleType,
      'vehicleModel': vehicleModel,
      'plateNumber': plateNumber,
      'pickupAddress': pickupAddress,
      'dropAddress': dropAddress,
      'pickupLat': pickupLocation.latitude,
      'pickupLng': pickupLocation.longitude,
      'dropLat': dropLocation.latitude,
      'dropLng': dropLocation.longitude,
      'riderLat': riderLocation?.latitude,
      'riderLng': riderLocation?.longitude,
      'estimatedFare': estimatedFare,
      'distanceKm': distanceKm,
      'status': status,
      'rating': rating,
      'reviewMessage': reviewMessage,
      'reviewedAt': reviewedAt != null ? Timestamp.fromDate(reviewedAt!) : null,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }
}

class OnlineRiderInfo {
  final String uid;
  final LatLng location;
  final String vehicleType;
  final String vehicleModel;

  const OnlineRiderInfo({
    required this.uid,
    required this.location,
    this.vehicleType = 'Bike',
    this.vehicleModel = 'Motorbike',
  });
}

class RideOffer {
  final String riderId;
  final String riderName;
  final String riderPhone;
  final String vehicleType;
  final String vehicleModel;
  final String plateNumber;
  final LatLng riderLocation;
  final double distanceToPickupKm;
  final double offeredFare;
  final double passengerFare;
  final double rating;
  final String status; // 'pending', 'accepted', 'declined', 'closed'
  final DateTime createdAt;

  const RideOffer({
    required this.riderId,
    required this.riderName,
    required this.riderPhone,
    required this.vehicleType,
    required this.vehicleModel,
    required this.plateNumber,
    required this.riderLocation,
    required this.distanceToPickupKm,
    required this.offeredFare,
    required this.passengerFare,
    required this.rating,
    required this.status,
    required this.createdAt,
  });

  factory RideOffer.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return RideOffer(
      riderId: data['riderId'] ?? doc.id,
      riderName: data['riderName'] ?? 'Driver',
      riderPhone: data['riderPhone'] ?? '',
      vehicleType: data['vehicleType'] ?? 'Bike',
      vehicleModel: data['vehicleModel'] ?? '',
      plateNumber: data['plateNumber'] ?? '',
      riderLocation: LatLng(
        (data['riderLat'] as num?)?.toDouble() ?? 32.9861,
        (data['riderLng'] as num?)?.toDouble() ?? 70.6042,
      ),
      distanceToPickupKm: (data['distanceToPickupKm'] as num?)?.toDouble() ?? 0.5,
      offeredFare: (data['offeredFare'] as num?)?.toDouble() ?? 300.0,
      passengerFare: (data['passengerFare'] as num?)?.toDouble() ?? 300.0,
      rating: (data['rating'] as num?)?.toDouble() ?? 5.0,
      status: data['status'] ?? 'pending',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

class RideService {
  final CollectionReference _ridesRef = FirebaseFirestore.instance.collection('rides');

  /// 1. Create a new ride request (targeted to specific vehicle type)
  Future<String> requestRide({
    required String customerId,
    required String customerName,
    required String customerPhone,
    required String pickupAddress,
    required String dropAddress,
    required LatLng pickupLocation,
    required LatLng dropLocation,
    required double estimatedFare,
    required double distanceKm,
    String requestedVehicleType = 'Bike',
  }) async {
    final normalizedVehicle = VehicleCatalog.normalizeKey(requestedVehicleType);
    final docRef = await _ridesRef.add({
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'requestedVehicleType': normalizedVehicle,
      'pickupAddress': pickupAddress,
      'dropAddress': dropAddress,
      'pickupLat': pickupLocation.latitude,
      'pickupLng': pickupLocation.longitude,
      'dropLat': dropLocation.latitude,
      'dropLng': dropLocation.longitude,
      'riderLat': null,
      'riderLng': null,
      'estimatedFare': estimatedFare,
      'distanceKm': distanceKm,
      'status': 'requested',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }

  /// 2. Stream a specific ride for real-time customer and rider tracking
  Stream<RideModel?> streamRide(String rideId) {
    return _ridesRef.doc(rideId).snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      return RideModel.fromFirestore(snapshot);
    });
  }

  /// Maximum valid age in seconds for a pending ride request to be broadcast to drivers (3 minutes)
  static const int maxRideRequestAgeSeconds = 180;

  /// 3. Stream all pending active ride requests for riders (filtered for freshness)
  Stream<List<RideModel>> streamAvailableRides() {
    return _ridesRef
        .where('status', isEqualTo: 'requested')
        .snapshots()
        .map((snapshot) {
          final now = DateTime.now();
          final validRides = <RideModel>[];
          for (final doc in snapshot.docs) {
            final ride = RideModel.fromFirestore(doc);
            final ageSeconds = now.difference(ride.createdAt).inSeconds;
            // A request is valid if created within the last 120 seconds (clock skew is tolerated)
            if (ageSeconds <= maxRideRequestAgeSeconds) {
              validRides.add(ride);
            } else {
              // Asynchronously auto-expire stale/dummy test requests in Firestore
              _ridesRef.doc(ride.id).update({
                'status': 'expired',
                'expiredAt': FieldValue.serverTimestamp(),
              }).catchError((e) {
                debugPrint('Auto-expire stale ride error: $e');
              });
            }
          }
          return validRides;
        });
  }

  /// Explicitly clean up all old/dummy requested rides left in Firestore
  Future<void> purgeStaleRequestedRides() async {
    try {
      final snapshot = await _ridesRef.where('status', isEqualTo: 'requested').get();
      final now = DateTime.now();
      final batch = FirebaseFirestore.instance.batch();
      int count = 0;
      for (final doc in snapshot.docs) {
        final data = doc.data() as Map<String, dynamic>?;
        final createdAt = (data?['createdAt'] as Timestamp?)?.toDate();
        if (createdAt == null || now.difference(createdAt).inSeconds > maxRideRequestAgeSeconds) {
          batch.update(doc.reference, {
            'status': 'expired',
            'expiredAt': FieldValue.serverTimestamp(),
          });
          count++;
        }
      }
      if (count > 0) {
        await batch.commit();
        debugPrint('Successfully purged $count stale/dummy ride requests from Firestore.');
      }
    } catch (e) {
      debugPrint('Error purging stale rides: $e');
    }
  }

  /// 4. Rider accepts a ride request (uses a Firestore transaction to prevent race conditions when multiple riders accept)
  Future<bool> acceptRide({
    required String rideId,
    required String riderId,
    required String riderName,
    required String riderPhone,
    String? vehicleType,
    String? vehicleModel,
    String? plateNumber,
    required LatLng riderLocation,
  }) async {
    try {
      final docRef = _ridesRef.doc(rideId);
      final success = await FirebaseFirestore.instance.runTransaction<bool>((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) {
          return false;
        }
        final data = snapshot.data() as Map<String, dynamic>?;
        final currentStatus = data?['status'] as String?;
        if (currentStatus != 'requested') {
          // Ride was already accepted by another rider or cancelled
          return false;
        }
        final reqVehicle = data?['requestedVehicleType']?.toString();
        if (!VehicleCatalog.matches(vehicleType, reqVehicle)) {
          return false;
        }

        transaction.update(docRef, {
          'riderId': riderId,
          'riderName': riderName,
          'riderPhone': riderPhone,
          'vehicleType': vehicleType,
          'vehicleModel': vehicleModel,
          'plateNumber': plateNumber,
          'riderLat': riderLocation.latitude,
          'riderLng': riderLocation.longitude,
          'status': 'accepted',
          'acceptedAt': FieldValue.serverTimestamp(),
        });
        return true;
      });

      if (success) {
        _onlineRidersRef.doc(riderId).set({
          'isOnTrip': true,
          'currentRideId': rideId,
        }, SetOptions(merge: true)).catchError((_) {});
        await _deductRideCommissionIfNeeded(
          docRef: docRef,
          tripKind: 'local',
        );
      }
      return success;
    } catch (e) {
      debugPrint('Error in acceptRide transaction: $e');
      return false;
    }
  }

  /// 4.0a Driver submits a fare offer (either matching passenger offer or counter-offer)
  Future<bool> submitDriverOffer({
    required String rideId,
    required String riderId,
    required String riderName,
    required String riderPhone,
    required String vehicleType,
    required String vehicleModel,
    required String plateNumber,
    required LatLng riderLocation,
    required double distanceToPickupKm,
    required double offeredFare,
    required double passengerFare,
    required double rating,
  }) async {
    try {
      final rideSnap = await _ridesRef.doc(rideId).get();
      if (!rideSnap.exists) return false;
      final rideData = rideSnap.data() as Map<String, dynamic>?;
      if (rideData?['status'] != 'requested') return false;
      final reqVehicle = rideData?['requestedVehicleType']?.toString();
      if (!VehicleCatalog.matches(vehicleType, reqVehicle)) return false;

      await _ridesRef.doc(rideId).collection('offers').doc(riderId).set({
        'riderId': riderId,
        'riderName': riderName,
        'riderPhone': riderPhone,
        'vehicleType': vehicleType,
        'vehicleModel': vehicleModel,
        'plateNumber': plateNumber,
        'riderLat': riderLocation.latitude,
        'riderLng': riderLocation.longitude,
        'distanceToPickupKm': distanceToPickupKm,
        'offeredFare': offeredFare,
        'passengerFare': passengerFare,
        'rating': rating,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (e) {
      debugPrint('Error submitting driver offer: $e');
      return false;
    }
  }

  /// 4.0b Stream all pending driver offers for a requested ride
  Stream<List<RideOffer>> streamRideOffers(String rideId) {
    return _ridesRef
        .doc(rideId)
        .collection('offers')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) => RideOffer.fromFirestore(d)).toList();
          list.sort((a, b) {
            final fareCmp = a.offeredFare.compareTo(b.offeredFare);
            if (fareCmp != 0) return fareCmp;
            return a.distanceToPickupKm.compareTo(b.distanceToPickupKm);
          });
          return list;
        });
  }

  /// 4.0c Stream a specific driver's own offer document for real-time status
  Stream<RideOffer?> streamMyOfferForRide(String rideId, String riderId) {
    return _ridesRef
        .doc(rideId)
        .collection('offers')
        .doc(riderId)
        .snapshots()
        .map((doc) => doc.exists ? RideOffer.fromFirestore(doc) : null);
  }

  /// 4.0d Passenger declines a specific driver's offer
  Future<void> declineRideOffer(String rideId, String riderId) async {
    try {
      await _ridesRef.doc(rideId).collection('offers').doc(riderId).update({
        'status': 'declined',
      });
    } catch (e) {
      debugPrint('Error declining ride offer: $e');
    }
  }

  /// 4.0e Driver withdraws their own pending offer
  Future<void> withdrawDriverOffer(String rideId, String riderId) async {
    try {
      await _ridesRef.doc(rideId).collection('offers').doc(riderId).delete();
    } catch (e) {
      debugPrint('Error withdrawing driver offer: $e');
    }
  }

  /// 4.0f Passenger accepts one driver's offer -> assigns driver & removes all other offers
  Future<bool> acceptDriverOffer({
    required String rideId,
    required RideOffer offer,
  }) async {
    try {
      final docRef = _ridesRef.doc(rideId);
      final success = await FirebaseFirestore.instance.runTransaction<bool>((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return false;
        final data = snapshot.data() as Map<String, dynamic>?;
        if (data?['status'] != 'requested') return false;

        transaction.update(docRef, {
          'riderId': offer.riderId,
          'riderName': offer.riderName,
          'riderPhone': offer.riderPhone,
          'vehicleType': offer.vehicleType,
          'vehicleModel': offer.vehicleModel,
          'plateNumber': offer.plateNumber,
          'riderLat': offer.riderLocation.latitude,
          'riderLng': offer.riderLocation.longitude,
          'estimatedFare': offer.offeredFare,
          'status': 'accepted',
          'acceptedAt': FieldValue.serverTimestamp(),
        });
        return true;
      });

      if (success) {
        _onlineRidersRef.doc(offer.riderId).set({
          'isOnTrip': true,
          'currentRideId': rideId,
        }, SetOptions(merge: true)).catchError((_) {});

        // Mark accepted offer & remove/close all other pending offers
        final offersSnap = await docRef.collection('offers').get();
        final batch = FirebaseFirestore.instance.batch();
        for (final doc in offersSnap.docs) {
          if (doc.id == offer.riderId) {
            batch.update(doc.reference, {'status': 'accepted'});
          } else {
            batch.delete(doc.reference);
          }
        }
        await batch.commit().catchError((_) {});
        await _deductRideCommissionIfNeeded(
          docRef: docRef,
          tripKind: 'local',
        );
      }
      return success;
    } catch (e) {
      debugPrint('Error accepting driver offer: $e');
      return false;
    }
  }

  /// 4.0g Passenger raises/updates their offered fare while waiting for drivers
  Future<void> updatePassengerOffer(String rideId, double newFare) async {
    try {
      await _ridesRef.doc(rideId).update({
        'estimatedFare': newFare,
        'offerUpdatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error updating passenger offer: $e');
    }
  }

  /// 4.1 Start Trip / Passenger Onboard (deducts platform commission immediately on ride start)
  Future<void> startTrip(String rideId) async {
    await _ridesRef.doc(rideId).update({
      'status': 'in_progress',
      'startedAt': FieldValue.serverTimestamp(),
    });
    await _deductRideCommissionIfNeeded(
      docRef: _ridesRef.doc(rideId),
      tripKind: 'local',
    );
  }

  /// 5. Update rider's live coordinates in real-time
  Future<void> updateRiderLocation(String rideId, LatLng riderLocation) async {
    await _ridesRef.doc(rideId).update({
      'riderLat': riderLocation.latitude,
      'riderLng': riderLocation.longitude,
    });
  }

  /// 6. Complete a ride
  Future<void> completeRide(String rideId) async {
    final doc = await _ridesRef.doc(rideId).get();
    final data = doc.data() as Map<String, dynamic>?;
    final riderId = data?['riderId'] as String?;

    await _ridesRef.doc(rideId).update({
      'status': 'completed',
      'completedAt': FieldValue.serverTimestamp(),
    });

    if (riderId != null) {
      await _onlineRidersRef.doc(riderId).set({
        'isOnTrip': false,
        'currentRideId': null,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).catchError((_) {});
      await _deductRideCommissionIfNeeded(
        docRef: _ridesRef.doc(rideId),
        tripKind: 'local',
      );
    }
  }

  /// 7. Cancel a ride
  Future<bool> cancelRide(String rideId, {bool allowInProgress = true}) async {
    final doc = await _ridesRef.doc(rideId).get();
    final data = doc.data() as Map<String, dynamic>?;
    final currentStatus = data?['status'] as String?;
    if (!allowInProgress && (currentStatus == 'in_progress' || currentStatus == 'completed')) {
      return false;
    }
    final riderId = data?['riderId'] as String?;

    await _ridesRef.doc(rideId).update({
      'status': 'cancelled',
      'cancelledAt': FieldValue.serverTimestamp(),
    });

    if (riderId != null) {
      await _onlineRidersRef.doc(riderId).set({
        'isOnTrip': false,
        'currentRideId': null,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).catchError((_) {});
    }
    return true;
  }

  /// 8. Stream real ride history for a customer or rider from Firestore
  Stream<List<RideModel>> streamUserRides({required String uid, required bool isRider}) {
    final queryField = isRider ? 'riderId' : 'customerId';
    return _ridesRef
        .where(queryField, isEqualTo: uid)
        .snapshots()
        .map((snapshot) {
          final rides = snapshot.docs.map((d) => RideModel.fromFirestore(d)).toList();
          rides.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return rides;
        });
  }

  /// 9. Stream today's real completed rides and earnings for a rider
  Stream<Map<String, num>> streamRiderTodayStats(String riderId) {
    return _ridesRef
        .where('riderId', isEqualTo: riderId)
        .where('status', isEqualTo: 'completed')
        .snapshots()
        .map((snapshot) {
          final now = DateTime.now();
          final startOfDay = DateTime(now.year, now.month, now.day);

          int count = 0;
          double earnings = 0.0;

          for (final doc in snapshot.docs) {
            final ride = RideModel.fromFirestore(doc);
            if (ride.createdAt.isAfter(startOfDay)) {
              count++;
              earnings += ride.estimatedFare;
            }
          }
          return {
            'rides': count,
            'earnings': earnings,
          };
        });
  }

  final CollectionReference _onlineRidersRef = FirebaseFirestore.instance.collection('online_riders');

  /// 10. Update rider online status in Firestore (always preserves last known GPS in users/{uid})
  Future<void> setRiderOnlineStatus({
    required String uid,
    required bool isOnline,
    LatLng? location,
    String? vehicleType,
    String? vehicleModel,
  }) async {
    final normalizedVehicle = vehicleType != null ? VehicleCatalog.normalizeKey(vehicleType) : null;
    if (isOnline && location != null) {
      String? token;
      try {
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {}

      final onlineData = <String, dynamic>{
        'uid': uid,
        'isOnline': true,
        'lat': location.latitude,
        'lng': location.longitude,
        'vehicleType': normalizedVehicle ?? 'Bike',
        'vehicleModel': vehicleModel ?? 'Motorbike',
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (token != null && token.isNotEmpty) {
        onlineData['fcmToken'] = token;
        onlineData['fcmTokenUpdatedAt'] = FieldValue.serverTimestamp();
      }

      await _onlineRidersRef.doc(uid).set(onlineData, SetOptions(merge: true));
      await updateDriverLastLocation(
        uid: uid,
        location: location,
        isOnlineNow: true,
        fcmToken: token,
        resolveAddress: true,
      );
    } else {
      try {
        await _onlineRidersRef.doc(uid).delete();
      } catch (e) {
        debugPrint('Delete online rider error: $e');
      }
      FirebaseFirestore.instance.collection('users').doc(uid).set({
        'isOnlineNow': false,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).catchError((_) {});
    }
  }

  static final Map<String, DateTime> _lastGeocodeTime = {};
  static final Map<String, LatLng> _lastGeocodeLoc = {};

  /// Known Pakistan cities & regions for zero-latency city identification from GPS
  static const Map<String, LatLng> knownCities = {
    'Bannu': LatLng(32.9861, 70.6042),
    'Lakki Marwat': LatLng(32.6079, 70.9114),
    'Karak': LatLng(33.1163, 71.0935),
    'Dera Ismail Khan': LatLng(31.8327, 70.9024),
    'Kohat': LatLng(33.5889, 71.4429),
    'Miran Shah': LatLng(33.0005, 70.0711),
    'Tank': LatLng(32.2162, 70.3820),
    'Peshawar': LatLng(34.0151, 71.5249),
    'Mardan': LatLng(34.1986, 72.0404),
    'Nowshera': LatLng(34.0158, 71.9747),
    'Swabi': LatLng(34.1202, 72.4698),
    'Abbottabad': LatLng(34.1688, 73.2215),
    'Islamabad / Rawalpindi': LatLng(33.6844, 73.0479),
    'Mianwali': LatLng(32.5839, 71.5370),
    'Attock': LatLng(33.7680, 72.3607),
    'Lahore': LatLng(31.5204, 74.3587),
    'Karachi': LatLng(24.8607, 67.0011),
  };

  /// Quickly identify closest city name from coordinates
  static String inferNearestCityName(LatLng loc) {
    String closest = 'Unknown Area';
    double minMeters = double.infinity;
    knownCities.forEach((city, coords) {
      final d = LocationService.getDistanceBetween(loc, coords);
      if (d < minMeters) {
        minMeters = d;
        closest = city;
      }
    });
    if (minMeters <= 45000) return closest;
    return '${loc.latitude.toStringAsFixed(3)}, ${loc.longitude.toStringAsFixed(3)}';
  }

  /// Always save driver's latest GPS coordinates & resolved city/address onto `users/{uid}`
  Future<void> updateDriverLastLocation({
    required String uid,
    required LatLng location,
    bool? isOnlineNow,
    String? fcmToken,
    bool resolveAddress = false,
  }) async {
    final inferredCity = inferNearestCityName(location);
    final Map<String, dynamic> userUpdate = {
      'lastLat': location.latitude,
      'lastLng': location.longitude,
      'lastCity': inferredCity,
      'lastLocationUpdatedAt': FieldValue.serverTimestamp(),
    };
    if (isOnlineNow != null) {
      userUpdate['isOnlineNow'] = isOnlineNow;
    }
    if (fcmToken != null && fcmToken.isNotEmpty) {
      userUpdate['fcmToken'] = fcmToken;
      userUpdate['fcmTokenUpdatedAt'] = FieldValue.serverTimestamp();
    }

    final now = DateTime.now();
    final prevTime = _lastGeocodeTime[uid];
    final prevLoc = _lastGeocodeLoc[uid];
    final movedMeters = prevLoc != null ? LocationService.getDistanceBetween(prevLoc, location) : 99999.0;
    final shouldGeocode = resolveAddress ||
        prevTime == null ||
        now.difference(prevTime).inMinutes >= 5 ||
        movedMeters >= 800;

    if (shouldGeocode) {
      _lastGeocodeTime[uid] = now;
      _lastGeocodeLoc[uid] = location;
      try {
        final addr = await LocationService.getAddressFromCoordinates(location);
        if (addr.isNotEmpty && !addr.startsWith('Current Location (')) {
          userUpdate['lastAddress'] = addr;
        }
      } catch (_) {}
    }

    await FirebaseFirestore.instance.collection('users').doc(uid).set(userUpdate, SetOptions(merge: true)).catchError((e) {
      debugPrint('Error updating driver last location: $e');
    });
  }

  /// 11. Update live GPS coordinates of online rider
  Future<void> updateOnlineRiderPosition({
    required String uid,
    required LatLng location,
  }) async {
    await _onlineRidersRef.doc(uid).set({
      'isOnline': true,
      'lat': location.latitude,
      'lng': location.longitude,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await updateDriverLastLocation(uid: uid, location: location, isOnlineNow: true);
  }

  /// 12. Stream all genuinely active online rider locations for passenger / guest map view
  Stream<List<LatLng>> streamOnlineRiders() {
    return _onlineRidersRef
        .snapshots()
        .map((snapshot) {
          final riders = <LatLng>[];
          final now = DateTime.now();
          for (final doc in snapshot.docs) {
            final data = doc.data() as Map<String, dynamic>?;
            if (data != null && (data['isOnline'] == true)) {
              // Resilient stale check: Only filter out if no ping for > 45 minutes.
              // Note: clock skew between device and server is tolerated to avoid dropping active drivers.
              final updatedAt = data['updatedAt'];
              if (updatedAt is Timestamp) {
                final lastPing = updatedAt.toDate();
                final diffMinutes = now.difference(lastPing).inMinutes;
                if (diffMinutes >= 45) {
                  continue; // Rider app has been dormant for over 45 minutes
                }
              }
              final lat = (data['lat'] as num?)?.toDouble();
              final lng = (data['lng'] as num?)?.toDouble();
              if (lat != null && lng != null && (lat != 0.0 || lng != 0.0)) {
                riders.add(LatLng(lat, lng));
              }
            }
          }
          return riders;
        });
  }

  /// Stream full details of active online riders
  Stream<List<OnlineRiderInfo>> streamOnlineRiderDetails() {
    return _onlineRidersRef
        .snapshots()
        .map((snapshot) {
          final riders = <OnlineRiderInfo>[];
          final now = DateTime.now();
          for (final doc in snapshot.docs) {
            final data = doc.data() as Map<String, dynamic>?;
            if (data != null && (data['isOnline'] == true)) {
              final updatedAt = data['updatedAt'];
              if (updatedAt is Timestamp) {
                final lastPing = updatedAt.toDate();
                final diffMinutes = now.difference(lastPing).inMinutes;
                if (diffMinutes >= 45) {
                  continue;
                }
              }
              final lat = (data['lat'] as num?)?.toDouble();
              final lng = (data['lng'] as num?)?.toDouble();
              if (lat != null && lng != null && (lat != 0.0 || lng != 0.0)) {
                riders.add(
                  OnlineRiderInfo(
                    uid: doc.id,
                    location: LatLng(lat, lng),
                    vehicleType: (data['vehicleType'] as String?) ?? 'Bike',
                    vehicleModel: (data['vehicleModel'] as String?) ?? 'Motorbike',
                  ),
                );
              }
            }
          }
          return riders;
        });
  }

  /// 13. Submit a review from the passenger for the rider
  Future<void> submitRideReview({
    required String rideId,
    required String riderId,
    required String customerId,
    required String customerName,
    required double rating,
    required String message,
  }) async {
    // 1. Update the ride record
    await _ridesRef.doc(rideId).update({
      'rating': rating,
      'reviewMessage': message,
      'reviewedAt': FieldValue.serverTimestamp(),
    });

    // 2. Add to rider's reviews subcollection
    final riderReviewsRef = FirebaseFirestore.instance
        .collection('users')
        .doc(riderId)
        .collection('reviews');

    await riderReviewsRef.doc(rideId).set({
      'rideId': rideId,
      'customerId': customerId,
      'customerName': customerName,
      'rating': rating,
      'message': message,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // 3. Update rider's overall rating stats in users collection
    final userRef = FirebaseFirestore.instance.collection('users').doc(riderId);
    final userDoc = await userRef.get();
    final data = userDoc.data() ?? {};

    final currentTotalRatings = (data['totalRatings'] as num?)?.toInt() ?? 0;
    final currentRatingSum = (data['ratingSum'] as num?)?.toDouble() ?? 0.0;

    final newTotalRatings = currentTotalRatings + 1;
    final newRatingSum = currentRatingSum + rating;
    final newAverageRating = newRatingSum / newTotalRatings;

    await userRef.set({
      'rating': double.parse(newAverageRating.toStringAsFixed(1)),
      'totalRatings': newTotalRatings,
      'ratingSum': newRatingSum,
      'latestReview': {
        'customerName': customerName,
        'rating': rating,
        'message': message,
        'createdAt': DateTime.now().toIso8601String(),
      },
    }, SetOptions(merge: true));
  }

  /// 14. Stream all past reviews for a rider
  Stream<List<Map<String, dynamic>>> streamRiderReviews(String riderId) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(riderId)
        .collection('reviews')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((d) => d.data()).toList());
  }

  /// 15. Stream rider public profile summary (rating, total ratings, latest review)
  Stream<Map<String, dynamic>?> streamRiderProfile(String riderId) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(riderId)
        .snapshots()
        .map((doc) => doc.data());
  }

  /// 16. Stream all registered users by role (admin)
  Stream<List<Map<String, dynamic>>> streamUsers({String? role}) {
    Query query = FirebaseFirestore.instance.collection('users');
    if (role != null) {
      query = query.where('role', isEqualTo: role);
    }
    return query.snapshots().map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        data['uid'] = doc.id;
        return data;
      }).toList();
    });
  }

  /// 17. Stream all rides for overall admin analytics
  Stream<List<RideModel>> streamAllRides() {
    return _ridesRef.snapshots().map((snapshot) {
      final list = snapshot.docs.map((doc) => RideModel.fromFirestore(doc)).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// 18. Stream all intercity bookings (admin)
  Stream<List<Map<String, dynamic>>> streamAllIntercityBookings() {
    return FirebaseFirestore.instance
        .collection('intercity_bookings')
        .snapshots()
        .map((snapshot) {
          final list = snapshot.docs.map((d) {
            final data = d.data();
            data['id'] = d.id;
            return data;
          }).toList();
          return list;
        });
  }

  /// 19. Admin assign driver & confirm intercity booking
  Future<void> assignDriverToIntercityBooking({
    required String bookingId,
    required String riderId,
    required String riderName,
    required String riderPhone,
    String? vehicleModel,
    String? plateNumber,
    int? confirmedFare,
  }) async {
    final Map<String, dynamic> updateData = {
      'riderId': riderId,
      'riderName': riderName,
      'riderPhone': riderPhone,
      'status': 'confirmed',
      'assignedAt': FieldValue.serverTimestamp(),
    };
    if (vehicleModel != null) updateData['vehicleModel'] = vehicleModel;
    if (plateNumber != null) updateData['plateNumber'] = plateNumber;
    if (confirmedFare != null && confirmedFare > 0) {
      updateData['fare'] = confirmedFare;
      updateData['fareConfirmed'] = true;
      updateData['fareSetAt'] = FieldValue.serverTimestamp();
    }

    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update(updateData);
  }

  /// 19b. Admin sets final amount & confirms intercity booking (with or without driver assigned yet)
  Future<void> adminSetIntercityFinalFare({
    required String bookingId,
    required int finalFare,
    String? adminNote,
  }) async {
    final docSnap = await FirebaseFirestore.instance.collection('intercity_bookings').doc(bookingId).get();
    final curData = docSnap.data() ?? {};
    final hasDriver = (curData['riderName'] as String?)?.isNotEmpty == true;

    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'fare': finalFare,
          'fareConfirmed': true,
          'status': hasDriver ? 'confirmed' : 'scheduled',
          'adminPriceResponse': adminNote?.isNotEmpty == true
              ? adminNote
              : 'Final fare PKR $finalFare confirmed by Admin.',
          'fareSetAt': FieldValue.serverTimestamp(),
        });
  }

  /// 19c. Assigned driver declines intercity booking (e.g. out of city or busy) so Admin can reassign
  Future<void> driverDeclineIntercityBooking({
    required String bookingId,
    required String driverName,
    required String reason,
  }) async {
    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'riderId': FieldValue.delete(),
          'riderName': FieldValue.delete(),
          'riderPhone': FieldValue.delete(),
          'status': 'scheduled',
          'lastDeclinedBy': driverName,
          'lastDeclineReason': reason,
          'declinedAt': FieldValue.serverTimestamp(),
        });
  }

  /// 20. Update intercity booking status
  Future<void> updateIntercityBookingStatus(String bookingId, String status) async {
    final docRef = FirebaseFirestore.instance.collection('intercity_bookings').doc(bookingId);
    await docRef.update({'status': status});
    if (status == 'assigned' || status == 'in_progress' || status == 'completed') {
      await _deductRideCommissionIfNeeded(
        docRef: docRef,
        tripKind: 'intercity',
      );
    }
  }

  /// 21. Admin approve passenger's offered negotiated price
  Future<void> adminApproveNegotiatedPrice(String bookingId, int approvedPrice) async {
    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'fare': approvedPrice,
          'negotiationStatus': 'price_approved',
          'status': 'scheduled',
          'adminPriceResponse': 'Price accepted by Admin. Ready for driver assignment.',
          'priceApprovedAt': FieldValue.serverTimestamp(),
        });
  }

  /// 22. Admin send counter-offer price to passenger
  Future<void> adminCounterNegotiatedPrice(String bookingId, int counterPrice, {String? adminMessage}) async {
    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'counterPrice': counterPrice,
          'negotiationStatus': 'admin_countered',
          'adminPriceResponse': adminMessage ?? 'Admin proposed PKR $counterPrice for this ride.',
          'counteredAt': FieldValue.serverTimestamp(),
        });
  }

  /// 23. Admin reject passenger's offered price
  Future<void> adminRejectNegotiatedPrice(String bookingId, {String? adminMessage}) async {
    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'negotiationStatus': 'price_rejected',
          'adminPriceResponse': adminMessage ?? 'Offered price is too low for this route and vehicle. Please re-offer or accept standard fare.',
          'rejectedAt': FieldValue.serverTimestamp(),
        });
  }

  /// 24. Passenger accept admin's counter price
  Future<void> passengerAcceptCounterPrice(String bookingId, int acceptedPrice) async {
    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'fare': acceptedPrice,
          'negotiationStatus': 'price_approved',
          'status': 'scheduled',
          'adminPriceResponse': 'Passenger agreed to PKR $acceptedPrice. Awaiting driver assignment.',
        });
  }

  /// 25. Passenger re-submit a new price offer
  Future<void> passengerReofferPrice(String bookingId, int newOfferedPrice) async {
    await FirebaseFirestore.instance
        .collection('intercity_bookings')
        .doc(bookingId)
        .update({
          'offeredFare': newOfferedPrice,
          'fare': newOfferedPrice,
          'negotiationStatus': 'under_review',
          'status': 'under_negotiation',
          'adminPriceResponse': 'Passenger revised offer to PKR $newOfferedPrice.',
          'reofferedAt': FieldValue.serverTimestamp(),
        });
  }

  // ==========================================
  // INTERCITY ROUTES & VEHICLE TYPES CONFIG
  // ==========================================

  /// Stream dynamic local ride pricing settings (per vehicle) configured by Admin
  Stream<Map<String, dynamic>> streamLocalPricing() {
    return FirebaseFirestore.instance
        .collection('app_settings')
        .doc('local_pricing')
        .snapshots()
        .map((snapshot) {
          final defaultRates = VehicleCatalog.defaultVehicleRatesMap();
          if (!snapshot.exists || snapshot.data() == null) {
            return {
              'baseFare': 80.0,
              'perKmRate': 25.0,
              'commissionPercent': 15.0,
              'vehicleRates': defaultRates,
            };
          }
          final data = snapshot.data()!;
          final rawRates = data['vehicleRates'] as Map<String, dynamic>?;
          final Map<String, dynamic> mergedRates = {};
          for (final entry in defaultRates.entries) {
            final custom = rawRates?[entry.key] as Map<String, dynamic>?;
            mergedRates[entry.key] = {
              'baseFare': (custom?['baseFare'] as num?)?.toDouble() ??
                  (entry.key == 'Bike' && data['baseFare'] is num
                      ? (data['baseFare'] as num).toDouble()
                      : entry.value['baseFare']!),
              'perKmRate': (custom?['perKmRate'] as num?)?.toDouble() ??
                  (entry.key == 'Bike' && data['perKmRate'] is num
                      ? (data['perKmRate'] as num).toDouble()
                      : entry.value['perKmRate']!),
            };
          }
          return {
            'baseFare': (data['baseFare'] as num?)?.toDouble() ?? 80.0,
            'perKmRate': (data['perKmRate'] as num?)?.toDouble() ?? 25.0,
            'commissionPercent': (data['commissionPercent'] as num?)?.toDouble() ?? 15.0,
            'vehicleRates': mergedRates,
          };
        });
  }

  /// Update local ride pricing settings (per-vehicle baseFare & perKmRate + commission)
  Future<void> updateLocalPricing({
    double? baseFare,
    double? perKmRate,
    required double commissionPercent,
    Map<String, Map<String, double>>? vehicleRates,
  }) async {
    final Map<String, dynamic> payload = {
      'commissionPercent': commissionPercent,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (baseFare != null) payload['baseFare'] = baseFare;
    if (perKmRate != null) payload['perKmRate'] = perKmRate;
    if (vehicleRates != null) {
      payload['vehicleRates'] = vehicleRates;
      final bikeRate = vehicleRates['Bike'];
      if (bikeRate != null) {
        payload['baseFare'] = bikeRate['baseFare'] ?? 80.0;
        payload['perKmRate'] = bikeRate['perKmRate'] ?? 25.0;
      }
    }
    await FirebaseFirestore.instance.collection('app_settings').doc('local_pricing').set(payload, SetOptions(merge: true));
  }

  /// Default fallback admin contact info
  static const Map<String, dynamic> defaultAdminContact = {
    'adminPhone': '+923451234567',
    'adminWhatsApp': '+923451234567',
    'adminEmail': 'info@jabirulabs.com',
    'supportAddress': 'Bannu / Peshawar, Khyber Pakhtunkhwa, Pakistan',
  };

  /// Stream dynamic admin contact info configured from Admin Panel
  Stream<Map<String, dynamic>> streamAdminContactInfo() {
    return FirebaseFirestore.instance
        .collection('app_settings')
        .doc('admin_contact')
        .snapshots()
        .map((snapshot) {
          if (!snapshot.exists || snapshot.data() == null) {
            return Map<String, dynamic>.from(defaultAdminContact);
          }
          final data = snapshot.data()!;
          return {
            'adminPhone': (data['adminPhone'] as String?)?.trim().isNotEmpty == true
                ? (data['adminPhone'] as String).trim()
                : defaultAdminContact['adminPhone'],
            'adminWhatsApp': (data['adminWhatsApp'] as String?)?.trim().isNotEmpty == true
                ? (data['adminWhatsApp'] as String).trim()
                : defaultAdminContact['adminWhatsApp'],
            'adminEmail': (data['adminEmail'] as String?)?.trim().isNotEmpty == true
                ? (data['adminEmail'] as String).trim()
                : defaultAdminContact['adminEmail'],
            'supportAddress': (data['supportAddress'] as String?)?.trim().isNotEmpty == true
                ? (data['supportAddress'] as String).trim()
                : defaultAdminContact['supportAddress'],
          };
        });
  }

  /// Get current admin contact info once
  Future<Map<String, dynamic>> getAdminContactInfo() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('admin_contact')
          .get();
      if (!doc.exists || doc.data() == null) {
        return Map<String, dynamic>.from(defaultAdminContact);
      }
      final data = doc.data()!;
      return {
        'adminPhone': (data['adminPhone'] as String?)?.trim().isNotEmpty == true
            ? (data['adminPhone'] as String).trim()
            : defaultAdminContact['adminPhone'],
        'adminWhatsApp': (data['adminWhatsApp'] as String?)?.trim().isNotEmpty == true
            ? (data['adminWhatsApp'] as String).trim()
            : defaultAdminContact['adminWhatsApp'],
        'adminEmail': (data['adminEmail'] as String?)?.trim().isNotEmpty == true
            ? (data['adminEmail'] as String).trim()
            : defaultAdminContact['adminEmail'],
        'supportAddress': (data['supportAddress'] as String?)?.trim().isNotEmpty == true
            ? (data['supportAddress'] as String).trim()
            : defaultAdminContact['supportAddress'],
      };
    } catch (_) {
      return Map<String, dynamic>.from(defaultAdminContact);
    }
  }

  /// Update admin contact info from Admin Panel
  Future<void> updateAdminContactInfo({
    required String adminPhone,
    required String adminWhatsApp,
    String? adminEmail,
    String? supportAddress,
  }) async {
    await FirebaseFirestore.instance.collection('app_settings').doc('admin_contact').set({
      'adminPhone': adminPhone.trim(),
      'adminWhatsApp': adminWhatsApp.trim(),
      'adminEmail': (adminEmail ?? defaultAdminContact['adminEmail']).trim(),
      'supportAddress': (supportAddress ?? defaultAdminContact['supportAddress']).trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Stream dynamic intercity routes configured by Admin
  Stream<List<Map<String, dynamic>>> streamIntercityRoutes() {
    return FirebaseFirestore.instance
        .collection('intercity_routes')
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((d) {
            final data = d.data();
            data['id'] = d.id;
            return data;
          }).toList();
        });
  }

  /// Add new intercity route
  Future<String> addIntercityRoute(Map<String, dynamic> routeData) async {
    final docRef = await FirebaseFirestore.instance.collection('intercity_routes').add({
      ...routeData,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }

  /// Update existing intercity route & pricing
  Future<void> updateIntercityRoute(String routeId, Map<String, dynamic> routeData) async {
    await FirebaseFirestore.instance.collection('intercity_routes').doc(routeId).update({
      ...routeData,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Delete intercity route
  Future<void> deleteIntercityRoute(String routeId) async {
    await FirebaseFirestore.instance.collection('intercity_routes').doc(routeId).delete();
  }

  /// Stream dynamic intercity vehicles configured by Admin
  Stream<List<Map<String, dynamic>>> streamIntercityVehicles() {
    return FirebaseFirestore.instance
        .collection('intercity_vehicles')
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((d) {
            final data = d.data();
            data['id'] = d.id;
            return data;
          }).toList();
        });
  }

  /// Add new intercity vehicle type
  Future<String> addIntercityVehicle(Map<String, dynamic> vehicleData) async {
    final docRef = await FirebaseFirestore.instance.collection('intercity_vehicles').add({
      ...vehicleData,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }

  /// Update existing vehicle type
  Future<void> updateIntercityVehicle(String vehicleId, Map<String, dynamic> vehicleData) async {
    await FirebaseFirestore.instance.collection('intercity_vehicles').doc(vehicleId).update({
      ...vehicleData,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Delete vehicle type
  Future<void> deleteIntercityVehicle(String vehicleId) async {
    await FirebaseFirestore.instance.collection('intercity_vehicles').doc(vehicleId).delete();
  }

  /// Seed initial default routes and vehicle types into Firestore if empty
  Future<void> seedDefaultIntercityRoutesAndVehicles() async {
    final routesColl = FirebaseFirestore.instance.collection('intercity_routes');
    final vehiclesColl = FirebaseFirestore.instance.collection('intercity_vehicles');

    final existingVehicles = await vehiclesColl.limit(1).get();
    if (existingVehicles.docs.isEmpty) {
      final defaultVehicles = [
        {
          'key': 'AC Sedan Car',
          'title': 'AC Sedan (Corolla / Yaris / City)',
          'subtitle': 'Air Conditioned, Trunk for Luggage, Up to 4 Pax',
          'capacity': 4,
        },
        {
          'key': 'Economy Car',
          'title': 'Economy Car (Alto / Cultus / WagonR)',
          'subtitle': 'Budget Intercity Travel, Up to 3-4 Pax',
          'capacity': 4,
        },
        {
          'key': 'Bike / Express',
          'title': 'Motorbike / Express Courier',
          'subtitle': 'Fast Solo Passenger or Urgent Parcels',
          'capacity': 1,
        },
        {
          'key': 'HiAce / 7-Seater',
          'title': 'HiAce / APV / Grand Cabin',
          'subtitle': 'Group & Family Travel, Heavy Luggage, 7-12 Pax',
          'capacity': 8,
        },
      ];
      for (final v in defaultVehicles) {
        await vehiclesColl.add({...v, 'createdAt': FieldValue.serverTimestamp()});
      }
    }

    final existingRoutes = await routesColl.limit(1).get();
    if (existingRoutes.docs.isEmpty) {
      final defaultRoutes = [
        {
          'from': 'Bannu',
          'to': 'Peshawar',
          'distanceKm': 180,
          'durationText': '3.5 Hours',
          'baseFares': {
            'AC Sedan Car': 6500,
            'Economy Car': 5000,
            'Bike / Express': 2800,
            'HiAce / 7-Seater': 9500,
          },
        },
        {
          'from': 'Bannu',
          'to': 'Islamabad / Rawalpindi',
          'distanceKm': 350,
          'durationText': '5.5 Hours (Motorway/CPEC)',
          'baseFares': {
            'AC Sedan Car': 12000,
            'Economy Car': 9500,
            'Bike / Express': 5500,
            'HiAce / 7-Seater': 16500,
          },
        },
        {
          'from': 'Islamabad / Rawalpindi',
          'to': 'Bannu',
          'distanceKm': 350,
          'durationText': '5.5 Hours (Motorway/CPEC)',
          'baseFares': {
            'AC Sedan Car': 12000,
            'Economy Car': 9500,
            'Bike / Express': 5500,
            'HiAce / 7-Seater': 16500,
          },
        },
        {
          'from': 'Peshawar',
          'to': 'Bannu',
          'distanceKm': 180,
          'durationText': '3.5 Hours',
          'baseFares': {
            'AC Sedan Car': 6500,
            'Economy Car': 5000,
            'Bike / Express': 2800,
            'HiAce / 7-Seater': 9500,
          },
        },
        {
          'from': 'Bannu',
          'to': 'Dera Ismail Khan',
          'distanceKm': 140,
          'durationText': '2.5 Hours',
          'baseFares': {
            'AC Sedan Car': 5000,
            'Economy Car': 4000,
            'Bike / Express': 2200,
            'HiAce / 7-Seater': 7500,
          },
        },
        {
          'from': 'Dera Ismail Khan',
          'to': 'Bannu',
          'distanceKm': 140,
          'durationText': '2.5 Hours',
          'baseFares': {
            'AC Sedan Car': 5000,
            'Economy Car': 4000,
            'Bike / Express': 2200,
            'HiAce / 7-Seater': 7500,
          },
        },
        {
          'from': 'Bannu',
          'to': 'Kohat',
          'distanceKm': 115,
          'durationText': '2.0 Hours',
          'baseFares': {
            'AC Sedan Car': 4200,
            'Economy Car': 3400,
            'Bike / Express': 1800,
            'HiAce / 7-Seater': 6200,
          },
        },
      ];
      for (final r in defaultRoutes) {
        await routesColl.add({...r, 'createdAt': FieldValue.serverTimestamp()});
      }
    }
  }

  /// 28. Stream assigned intercity bookings for a specific rider
  Stream<List<Map<String, dynamic>>> streamRiderIntercityBookings(String riderId) {
    return FirebaseFirestore.instance
        .collection('intercity_bookings')
        .where('riderId', isEqualTo: riderId)
        .snapshots()
        .map((snapshot) {
          final list = snapshot.docs.map((d) {
            final data = d.data();
            data['id'] = d.id;
            return data;
          }).toList();
          list.sort((a, b) {
            final aTime = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            final bTime = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            return bTime.compareTo(aTime);
          });
          return list;
        });
  }

  // =========================================================================
  // DRIVER PREPAID WALLET & AUTOMATIC PER-RIDE COMMISSION DEDUCTION
  // =========================================================================

  /// Read active platform commission percentage set by Admin in app_settings/local_pricing
  Future<double> getActiveCommissionPercent() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('app_settings').doc('local_pricing').get();
      final val = (doc.data()?['commissionPercent'] as num?)?.toDouble();
      return (val != null && val >= 0) ? val : 15.0;
    } catch (_) {
      return 15.0;
    }
  }

  /// Atomically credit, debit, or set a driver's walletBalance and write an audit transaction.
  /// Supports `source`: `'manual_admin'`, `'easypaisa_auto'`, `'jazzcash_auto'`, `'ride_commission'`.
  Future<int> adjustDriverWallet({
    required String driverUid,
    required num amount,
    required String mode, // 'credit' | 'debit' | 'set_balance'
    required String source,
    String? note,
    String? referenceId,
    double? commissionPercent,
  }) async {
    final firestore = FirebaseFirestore.instance;
    final userRef = firestore.collection('users').doc(driverUid);
    final txRef = firestore.collection('wallet_transactions').doc();

    final int newBalance = await firestore.runTransaction<int>((tx) async {
      final snap = await tx.get(userRef);
      final data = snap.data() ?? {};
      final int before = ((data['walletBalance'] as num?)?.toDouble() ?? 0.0).round();
      final int delta = amount.toDouble().round().abs();

      int after;
      if (mode == 'credit') {
        after = before + delta;
      } else if (mode == 'debit') {
        after = before - delta;
        if (after < 0) after = 0;
      } else {
        after = amount.toDouble().round();
        if (after < 0) after = 0;
      }

      tx.set(
        userRef,
        {
          'walletBalance': after,
          'walletUpdatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      tx.set(txRef, {
        'driverUid': driverUid,
        'driverName': (data['name'] ?? 'Driver').toString(),
        'source': source,
        'type': mode,
        'amount': mode == 'set_balance' ? after : delta,
        'balanceBefore': before,
        'balanceAfter': after,
        if (commissionPercent != null) 'commissionPercent': commissionPercent,
        if (referenceId != null) 'referenceId': referenceId,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });

      return after;
    });

    // If driver's balance drops to 0, automatically take them offline so they stop receiving requests
    if (newBalance <= 0) {
      final onlineRef = _onlineRidersRef.doc(driverUid);
      final onlineSnap = await onlineRef.get();
      if (onlineSnap.exists) {
        final oData = onlineSnap.data() as Map<String, dynamic>?;
        if (oData?['isOnTrip'] != true) {
          await onlineRef.set({
            'isOnline': false,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true)).catchError((_) {});
          await firestore.collection('users').doc(driverUid).set({
            'isOnlineNow': false,
          }, SetOptions(merge: true)).catchError((_) {});
        }
      }
    }

    return newBalance;
  }

  /// Gateway-ready helper for future Easypaisa / JazzCash auto-credit callbacks or manual Admin top-ups
  Future<int> creditDriverWallet({
    required String driverUid,
    required int amount,
    String source = 'manual_admin', // 'manual_admin' | 'easypaisa_auto' | 'jazzcash_auto'
    String? transactionRef,
    String? note,
  }) {
    return adjustDriverWallet(
      driverUid: driverUid,
      amount: amount,
      mode: 'credit',
      source: source,
      referenceId: transactionRef,
      note: note,
    );
  }

  /// Idempotently deducts the Admin-configured commission % when a ride completes
  Future<void> _deductRideCommissionIfNeeded({
    required DocumentReference docRef,
    required String tripKind,
  }) async {
    try {
      final snap = await docRef.get();
      if (!snap.exists) return;
      final data = (snap.data() as Map<String, dynamic>?) ?? {};
      if (data['commissionDeducted'] == true) return;

      final riderId = (data['riderId'] as String?)?.trim() ?? '';
      if (riderId.isEmpty || riderId == 'admin_assigned') return;

      double fare = 0.0;
      if (tripKind == 'intercity') {
        fare = (data['fare'] as num?)?.toDouble() ??
            (data['standardFare'] as num?)?.toDouble() ??
            0.0;
      } else {
        fare = (data['estimatedFare'] as num?)?.toDouble() ?? 0.0;
      }

      final commPercent = await getActiveCommissionPercent();
      final int cut = (fare * (commPercent / 100.0)).round();

      await docRef.set({
        'commissionDeducted': true,
        'commissionPercentApplied': commPercent,
        'commissionAmountDeducted': cut,
      }, SetOptions(merge: true));

      if (cut > 0) {
        final commLabel = commPercent == commPercent.roundToDouble()
            ? '${commPercent.toInt()}%'
            : '${commPercent.toStringAsFixed(1)}%';
        await adjustDriverWallet(
          driverUid: riderId,
          amount: cut,
          mode: 'debit',
          source: 'ride_commission',
          commissionPercent: commPercent,
          referenceId: docRef.id,
          note: '${tripKind == "intercity" ? "City-to-City" : "Local Ride"} fee ($commLabel of PKR ${fare.round()})',
        );
      }
    } catch (e) {
      debugPrint('Error deducting ride commission: $e');
    }
  }

  /// Stream recent wallet transactions for a driver (newest first)
  Stream<List<Map<String, dynamic>>> streamDriverWalletTransactions(String driverUid, {int limit = 15}) {
    return FirebaseFirestore.instance
        .collection('wallet_transactions')
        .where('driverUid', isEqualTo: driverUid)
        .snapshots()
        .map((snap) {
          final items = snap.docs.map((d) {
            final map = Map<String, dynamic>.from(d.data());
            map['id'] = d.id;
            return map;
          }).toList();
          items.sort((a, b) {
            final tA = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            final tB = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
            return tB.compareTo(tA);
          });
          return items.take(limit).toList();
        });
  }
}
