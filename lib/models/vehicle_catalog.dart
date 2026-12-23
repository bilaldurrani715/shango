import 'package:flutter/material.dart';

class VehicleOptionInfo {
  final String key;
  final String displayName;
  final String shortName;
  final String subtitle;
  final String imageAsset;
  final IconData fallbackIcon;
  final double defaultBaseFare;
  final double defaultPerKmRate;
  final bool opensIntercity;
  final String? intercityVehicleKey;

  const VehicleOptionInfo({
    required this.key,
    required this.displayName,
    required this.shortName,
    required this.subtitle,
    required this.imageAsset,
    required this.fallbackIcon,
    required this.defaultBaseFare,
    required this.defaultPerKmRate,
    this.opensIntercity = false,
    this.intercityVehicleKey,
  });
}

class VehicleCatalog {
  /// The 8 passenger-selectable local/intercity vehicles on CustomerHome
  static const List<VehicleOptionInfo> allVehicles = [
    VehicleOptionInfo(
      key: 'Bike',
      displayName: 'Motorcycle',
      shortName: 'Motorcycle',
      subtitle: 'Quick solo ride',
      imageAsset: 'assets/images/vehicles/motorcycle.png',
      fallbackIcon: Icons.two_wheeler,
      defaultBaseFare: 80.0,
      defaultPerKmRate: 25.0,
    ),
    VehicleOptionInfo(
      key: 'Auto',
      displayName: 'Rickshaw',
      shortName: 'Rickshaw',
      subtitle: '3-wheeler • Up to 3 pax',
      imageAsset: 'assets/images/vehicles/rickshaw.png',
      fallbackIcon: Icons.electric_rickshaw,
      defaultBaseFare: 120.0,
      defaultPerKmRate: 35.0,
    ),
    VehicleOptionInfo(
      key: 'Para Rickshaw',
      displayName: 'Sazgar',
      shortName: 'Sazgar',
      subtitle: 'Sazgar 3-wheeler ride',
      imageAsset: 'assets/images/vehicles/para_rickshaw.png',
      fallbackIcon: Icons.airport_shuttle,
      defaultBaseFare: 100.0,
      defaultPerKmRate: 30.0,
    ),
    VehicleOptionInfo(
      key: 'Alto / Mehran',
      displayName: 'Alto / Mehran',
      shortName: 'Alto / Mehran',
      subtitle: 'Mini car • Local ride',
      imageAsset: 'assets/images/vehicles/alto_mehran.png',
      fallbackIcon: Icons.directions_car,
      defaultBaseFare: 150.0,
      defaultPerKmRate: 40.0,
    ),
    VehicleOptionInfo(
      key: 'Ambulance',
      displayName: 'Ambulance',
      shortName: 'Ambulance',
      subtitle: 'Urgent medical transport',
      imageAsset: 'assets/images/vehicles/ambulance.png',
      fallbackIcon: Icons.medical_services_rounded,
      defaultBaseFare: 500.0,
      defaultPerKmRate: 60.0,
    ),
    VehicleOptionInfo(
      key: 'Car',
      displayName: 'Car (City to City)',
      shortName: 'Car (Intercity)',
      subtitle: 'Opens City-to-City booking',
      imageAsset: 'assets/images/vehicles/car.png',
      fallbackIcon: Icons.directions_car_filled,
      defaultBaseFare: 200.0,
      defaultPerKmRate: 55.0,
      opensIntercity: true,
      intercityVehicleKey: 'AC Sedan Car',
    ),
    VehicleOptionInfo(
      key: 'Truck',
      displayName: 'Truck',
      shortName: 'Truck',
      subtitle: 'Cargo & heavy load',
      imageAsset: 'assets/images/vehicles/truck.png',
      fallbackIcon: Icons.local_shipping,
      defaultBaseFare: 600.0,
      defaultPerKmRate: 80.0,
    ),
    VehicleOptionInfo(
      key: 'Bus',
      displayName: 'Bus',
      shortName: 'Bus',
      subtitle: 'Large group / coach',
      imageAsset: 'assets/images/vehicles/bus.png',
      fallbackIcon: Icons.directions_bus,
      defaultBaseFare: 800.0,
      defaultPerKmRate: 100.0,
    ),
    VehicleOptionInfo(
      key: 'Wagon',
      displayName: 'Wagon',
      shortName: 'Wagon',
      subtitle: 'Family van / 7+ pax',
      imageAsset: 'assets/images/vehicles/wagon.png',
      fallbackIcon: Icons.airport_shuttle_outlined,
      defaultBaseFare: 250.0,
      defaultPerKmRate: 50.0,
    ),
  ];

  /// Local in-city ride vehicles (Motorcycle, Rickshaw, Sazgar, Alto / Mehran)
  static const Set<String> _localKeys = {'Bike', 'Auto', 'Para Rickshaw', 'Alto / Mehran'};

  /// Vehicles that can be booked directly for in-city local rides
  static List<VehicleOptionInfo> get localVehicles =>
      allVehicles.where((v) => _localKeys.contains(v.key)).toList();

  /// Vehicles available for City-to-City bookings (Car, Wagon, Bus, Truck, Ambulance)
  static List<VehicleOptionInfo> get intercityVehicles =>
      allVehicles.where((v) => !_localKeys.contains(v.key)).toList();

  /// Driver registration vehicle choices
  static List<VehicleOptionInfo> get driverVehicleOptions => allVehicles;

  /// Normalize any stored/legacy vehicle string to canonical key
  static String normalizeKey(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    if (v.isEmpty) return 'Bike';

    // Check Sazgar / Para Rickshaw / Chingchi BEFORE general Rickshaw
    if (v.contains('sazgar') || v.contains('para') || v.contains('chingchi') || v.contains('chanchi') || v.contains('qingqi')) {
      return 'Para Rickshaw';
    }
    if (v.contains('ambulance') || v.contains('medical') || v.contains('emergency')) {
      return 'Ambulance';
    }
    if (v.contains('truck') || v.contains('cargo') || v.contains('loader') || v.contains('dumper')) {
      return 'Truck';
    }
    if (v.contains('bus') || v.contains('coach')) {
      return 'Bus';
    }
    if (v.contains('wagon') || v.contains('hiace') || v.contains('van') || v.contains('apv') || v.contains('grand cabin')) {
      return 'Wagon';
    }
    if (v.contains('auto') || v.contains('rickshaw') || v.contains('rekshwa') || v.contains('cng')) {
      return 'Auto';
    }
    if (v.contains('alto') || v.contains('mehran') || v.contains('mini car')) {
      return 'Alto / Mehran';
    }
    if (v.contains('car') || v.contains('taxi') || v.contains('sedan') || v.contains('cab') || v.contains('city to city')) {
      return 'Car';
    }
    if (v.contains('bike') || v.contains('motor') || v.contains('scooter') || v.contains('moter') || v.contains('cycle')) {
      return 'Bike';
    }
    return 'Bike';
  }

  /// Strict canonical match so ONLY the selected vehicle type receives the request
  static bool matches(String? driverVehicleType, String? requestedVehicleType) {
    final req = (requestedVehicleType ?? '').trim();
    if (req.isEmpty) {
      // Legacy local rides created before vehicle selection default to Bike
      return normalizeKey(driverVehicleType) == 'Bike';
    }
    return normalizeKey(driverVehicleType) == normalizeKey(req);
  }

  static VehicleOptionInfo byKey(String? raw) {
    final key = normalizeKey(raw);
    return allVehicles.firstWhere(
      (v) => v.key == key,
      orElse: () => allVehicles.first,
    );
  }

  static String displayNameFor(String? raw) => byKey(raw).displayName;

  static IconData iconFor(String? raw) => byKey(raw).fallbackIcon;

  static String imageAssetFor(String? raw) => byKey(raw).imageAsset;

  static double getBaseFare(String? vehicleKey, Map<String, dynamic>? pricingDoc) {
    final info = byKey(vehicleKey);
    final rates = pricingDoc?['vehicleRates'] as Map<String, dynamic>?;
    final entry = rates?[info.key] as Map<String, dynamic>?;
    if (entry != null && entry['baseFare'] is num) {
      return (entry['baseFare'] as num).toDouble();
    }
    if (info.key == 'Bike' && pricingDoc?['baseFare'] is num) {
      return (pricingDoc!['baseFare'] as num).toDouble();
    }
    return info.defaultBaseFare;
  }

  static double getPerKmRate(String? vehicleKey, Map<String, dynamic>? pricingDoc) {
    final info = byKey(vehicleKey);
    final rates = pricingDoc?['vehicleRates'] as Map<String, dynamic>?;
    final entry = rates?[info.key] as Map<String, dynamic>?;
    if (entry != null && entry['perKmRate'] is num) {
      return (entry['perKmRate'] as num).toDouble();
    }
    if (info.key == 'Bike' && pricingDoc?['perKmRate'] is num) {
      return (pricingDoc!['perKmRate'] as num).toDouble();
    }
    return info.defaultPerKmRate;
  }

  static int calculateLocalFare(
    String? vehicleKey,
    double distKm,
    Map<String, dynamic>? pricingDoc,
  ) {
    final base = getBaseFare(vehicleKey, pricingDoc);
    final perKm = getPerKmRate(vehicleKey, pricingDoc);
    return (base + (distKm * perKm)).round();
  }

  static Map<String, Map<String, double>> defaultVehicleRatesMap() {
    final Map<String, Map<String, double>> map = {};
    for (final v in localVehicles) {
      map[v.key] = {
        'baseFare': v.defaultBaseFare,
        'perKmRate': v.defaultPerKmRate,
      };
    }
    return map;
  }
}
