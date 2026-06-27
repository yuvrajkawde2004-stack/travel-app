import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const TravelOwnerApp());
}

class TravelOwnerApp extends StatelessWidget {
  const TravelOwnerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'FleetLedger',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.pinkAccent,
      ),
      home: const AuthGate(),
    );
  }
}

class Booking {
  int? id;
  String customerName;
  String contactNumber;
  String pickup;
  String drop;
  String vehicleNo;
  String driverName;
  double totalAmount;
  double paidAmount;
  DateTime date;

  Booking({
    this.id,
    required this.customerName,
    this.contactNumber = '',
    required this.pickup,
    required this.drop,
    required this.vehicleNo,
    required this.driverName,
    required this.totalAmount,
    required this.paidAmount,
    required this.date,
  });

  factory Booking.fromMap(Map<String, dynamic> map) {
    return Booking(
      id: map['id'] is int ? map['id'] : int.tryParse('${map['id'] ?? ''}'),
      customerName: map['customerName'] ?? '',
      contactNumber: map['contactNumber'] ?? '',
      pickup: map['pickup'] ?? '',
      drop: map['dropLocation'] ?? map['drop'] ?? '',
      vehicleNo: map['vehicleNo'] ?? '',
      driverName: map['driverName'] ?? '',
      totalAmount: ((map['totalAmount'] ?? 0) as num).toDouble(),
      paidAmount: ((map['paidAmount'] ?? 0) as num).toDouble(),
      date: DateTime.tryParse(map['date'] ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'customerName': customerName,
      'contactNumber': contactNumber,
      'pickup': pickup,
      'dropLocation': drop,
      'vehicleNo': vehicleNo,
      'driverName': driverName,
      'totalAmount': totalAmount,
      'paidAmount': paidAmount,
      'date': date.toIso8601String(),
    };
  }

  double get pendingAmount => totalAmount - paidAmount;
  bool get isPaid => pendingAmount <= 0;
}

class MaintenanceEntry {
  String type;
  String vehicleNo;
  double amount;
  DateTime date;

  MaintenanceEntry({
    required this.type,
    required this.vehicleNo,
    required this.amount,
    required this.date,
  });

  factory MaintenanceEntry.fromMap(Map<String, dynamic> map) {
    return MaintenanceEntry(
      type: map['type'] ?? 'Servicing',
      vehicleNo: map['vehicleNo'] ?? '',
      amount: ((map['amount'] ?? 0) as num).toDouble(),
      date: DateTime.parse(map['date']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'type': type,
      'vehicleNo': vehicleNo,
      'amount': amount,
      'date': date.toIso8601String(),
    };
  }
}

class DriverPaymentEntry {
  String driverName;
  double amount;
  DateTime date;

  DriverPaymentEntry({
    required this.driverName,
    required this.amount,
    required this.date,
  });

  factory DriverPaymentEntry.fromMap(Map<String, dynamic> map) {
    return DriverPaymentEntry(
      driverName: map['driverName'] ?? '',
      amount: ((map['amount'] ?? 0) as num).toDouble(),
      date: DateTime.parse(map['date']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'driverName': driverName,
      'amount': amount,
      'date': date.toIso8601String(),
    };
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool loading = true;
  bool loggedIn = false;
  String? userId;

  @override
  void initState() {
    super.initState();
    checkLogin();
  }

  Future<void> checkLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final savedLogin = prefs.getBool('isLoggedIn') ?? false;
    final savedUserId = prefs.getString('loggedInUserId');

    if (savedLogin && savedUserId != null && savedUserId.isNotEmpty) {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(savedUserId)
          .get();

      final data = doc.data();
      final isBlocked = data?['isBlocked'] == true;
      final forceLogout = data?['forceLogout'] == true;

      if (doc.exists && !isBlocked && !forceLogout) {
        await saveUserDeviceInfo(savedUserId);
        setState(() {
          loggedIn = true;
          userId = savedUserId;
          loading = false;
        });
        return;
      }

      await prefs.setBool('isLoggedIn', false);
      await prefs.remove('loggedInUserId');
      await prefs.remove('loggedInMobile');
    }

    setState(() {
      loggedIn = false;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (loggedIn && userId != null) {
      return HomePage(currentUserId: userId);
    }

    return const LoginPage();
  }
}

Future<Map<String, String>> getDeviceInfoText() async {
  try {
    final plugin = DeviceInfoPlugin();
    final android = await plugin.androidInfo;
    return {
      'deviceModel': '${android.manufacturer} ${android.model}',
      'androidVersion': android.version.release,
      'deviceId': android.id,
    };
  } catch (_) {
    return {
      'deviceModel': 'Unknown device',
      'androidVersion': 'Unknown',
      'deviceId': 'Unknown',
    };
  }
}

Future<void> saveUserDeviceInfo(String userId) async {
  final device = await getDeviceInfoText();
  await FirebaseFirestore.instance.collection('users').doc(userId).set({
    ...device,
    'lastLogin': FieldValue.serverTimestamp(),
    'status': 'active',
  }, SetOptions(merge: true));
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final mobile = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  bool loading = false;
  int titleTapCount = 0;

  @override
  void dispose() {
    mobile.dispose();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  String cleanMobile(String value) => value.replaceAll(RegExp(r'[^0-9]'), '');

  Future<void> userLogin() async {
    final mob = cleanMobile(mobile.text.trim());
    final name = username.text.trim();
    final pass = password.text.trim();

    if (mob.length != 10 || name.isEmpty || pass.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Mobile 10 digit, username ani password barobar bhara.'),
        ),
      );
      return;
    }

    setState(() => loading = true);

    try {
      final userId = mob;
      final ref = FirebaseFirestore.instance.collection('users').doc(userId);
      final doc = await ref.get();

      if (doc.exists) {
        final data = doc.data() ?? {};
        if (data['isBlocked'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Tumcha account block zala ahe.')),
          );
          setState(() => loading = false);
          return;
        }

        if ((data['password'] ?? '') != pass) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Password wrong ahe.')),
          );
          setState(() => loading = false);
          return;
        }

        await ref.set({
          'username': name,
          'mobile': mob,
          'password': pass,
          'forceLogout': false,
          'role': data['role'] ?? 'user',
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        final device = await getDeviceInfoText();
        await ref.set({
          'username': name,
          'mobile': mob,
          'password': pass,
          'role': 'user',
          'isBlocked': false,
          'forceLogout': false,
          'createdAt': FieldValue.serverTimestamp(),
          ...device,
        });
      }

      await saveUserDeviceInfo(userId);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isLoggedIn', true);
      await prefs.setString('loggedInUserId', userId);
      await prefs.setString('loggedInMobile', mob);

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomePage(currentUserId: userId)),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Login error: $e')),
      );
    }

    if (mounted) setState(() => loading = false);
  }

  void handleTitleTap() {
    titleTapCount++;
    if (titleTapCount >= 11) {
      titleTapCount = 0;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminLoginPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f1ff),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                GestureDetector(
                  onTap: handleTitleTap,
                  onLongPress: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AdminLoginPage()),
                    );
                  },
                  child: const Text(
                    'FleetLedger',
                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Security sathi login device info save keli jate.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                TextField(
                  controller: mobile,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Mobile Number',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: username,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: loading ? null : userLogin,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                      backgroundColor: Colors.pinkAccent,
                      foregroundColor: Colors.white,
                    ),
                    child: loading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('Login / Register'),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                            'Forgot password sathi admin la contact kara.'),
                      ),
                    );
                  },
                  child: const Text('Forgot Password?'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final adminCode = TextEditingController();
  final adminPassword = TextEditingController();

  static const String myAdminCode = 'YuvRaj';
  static const String myAdminPassword = '31121995';

  @override
  void dispose() {
    adminCode.dispose();
    adminPassword.dispose();
    super.dispose();
  }

  void loginAdmin() {
    if (adminCode.text.trim() == myAdminCode &&
        adminPassword.text.trim() == myAdminPassword) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AdminPanelPage()),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Admin code/password wrong ahe.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Login')),
      body: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            TextField(
              controller: adminCode,
              decoration: const InputDecoration(
                labelText: 'Admin Code',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: adminPassword,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Admin Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: loginAdmin,
                child: const Text('Open Admin Panel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AdminPanelPage extends StatelessWidget {
  const AdminPanelPage({super.key});

  String formatTime(dynamic value) {
    if (value is Timestamp) {
      return DateFormat('dd-MM-yyyy hh:mm a').format(value.toDate());
    }
    return 'Not available';
  }

  Future<void> updateUser(String id, Map<String, dynamic> data) async {
    await FirebaseFirestore.instance.collection('users').doc(id).update(data);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Panel'),
        actions: [
          IconButton(
            onPressed: () => Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const LoginPage()),
              (_) => false,
            ),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .orderBy('lastLogin', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final users = snapshot.data!.docs;
          if (users.isEmpty) {
            return const Center(child: Text('Ajun user login nahi.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: users.length,
            itemBuilder: (context, index) {
              final doc = users[index];
              final data = doc.data();
              final isBlocked = data['isBlocked'] == true;
              final forceLogout = data['forceLogout'] == true;

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${data['username'] ?? 'No name'}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      Text('Username: ${data['username'] ?? 'No name'}'),
                      Text('Mobile: ${data['mobile'] ?? doc.id}'),
                      Text('Password: ${data['password'] ?? 'Not saved'}'),
                      Text('Device: ${data['deviceModel'] ?? 'Unknown'}'),
                      Text('Android: ${data['androidVersion'] ?? 'Unknown'}'),
                      Text('Last Login: ${formatTime(data['lastLogin'])}'),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Block User'),
                        value: isBlocked,
                        onChanged: (value) async {
                          await updateUser(doc.id, {'isBlocked': value});
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Force Logout'),
                        value: forceLogout,
                        onChanged: (value) async {
                          await updateUser(doc.id, {'forceLogout': value});
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.currentUserId});

  final String? currentUserId;

  @override
  State<HomePage> createState() => _HomePageState();
}

String cap(String value) {
  if (value.isEmpty) return value;
  return value[0].toUpperCase() + value.substring(1);
}

class _HomePageState extends State<HomePage> {
  final List<Booking> bookings = [];
  final List<MaintenanceEntry> maintenanceList = [];
  final List<DriverPaymentEntry> driverPayments = [];
  final Set<int> notificationBookingKeys = {};
  final Map<int, String> notificationBookingTimes = {};
  final Map<String, String> bookingPhoneNumbers = {};

  int selectedIndex = 0;

  double get totalPayment => bookings.fold(0, (sum, b) => sum + b.totalAmount);

  double get paidPayment => bookings.fold(0, (sum, b) => sum + b.paidAmount);

  double get pendingPayment =>
      bookings.fold(0, (sum, b) => sum + b.pendingAmount);

  double get totalMaintenance =>
      maintenanceList.fold(0, (sum, m) => sum + m.amount);

  DocumentReference<Map<String, dynamic>>? get userDataRef {
    final id = widget.currentUserId;
    if (id == null || id.isEmpty) return null;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(id)
        .collection('appData')
        .doc('main');
  }

  Future<Map<String, dynamic>> getFirebaseAppData() async {
    final ref = userDataRef;
    if (ref == null) return {};
    try {
      final doc = await ref.get();
      return doc.data() ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<void> saveFirebaseAppData(Map<String, dynamic> data) async {
    final ref = userDataRef;
    if (ref == null) return;
    try {
      await ref.set({
        ...data,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> saveAllLocalDataToFirebase() async {
    await saveFirebaseAppData({
      'bookings_list': jsonEncode(bookings.map((e) => e.toMap()).toList()),
      'maintenance_list':
          jsonEncode(maintenanceList.map((e) => e.toMap()).toList()),
      'driver_payment_list':
          jsonEncode(driverPayments.map((e) => e.toMap()).toList()),
      'notification_booking_keys':
          notificationBookingKeys.map((e) => e.toString()).toList(),
      'notification_booking_times': jsonEncode(notificationBookingTimes.map(
        (key, value) => MapEntry(key.toString(), value),
      )),
      'booking_phone_numbers': jsonEncode(bookingPhoneNumbers),
    });
  }

  Future<void> checkUserAccess() async {
    if (widget.currentUserId == null) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.currentUserId)
          .get();
      final data = doc.data();
      if (data?['isBlocked'] == true || data?['forceLogout'] == true) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('isLoggedIn', false);
        await prefs.remove('loggedInUserId');
        await prefs.remove('loggedInMobile');

        if (!mounted) return;
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginPage()),
          (_) => false,
        );
      }
    } catch (_) {}
  }

  Future<void> logoutUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLoggedIn', false);
    await prefs.remove('loggedInUserId');
    await prefs.remove('loggedInMobile');

    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (_) => false,
    );
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await checkUserAccess();
      await loadBookings();
      await loadSavedExtraData();
      checkTomorrowNotificationBookings();
    });
  }

  Future<void> loadBookings() async {
    final prefs = await SharedPreferences.getInstance();
    final firebaseData = await getFirebaseAppData();
    final firebaseBookingText = firebaseData['bookings_list'];
    final bookingText =
        firebaseBookingText is String && firebaseBookingText.isNotEmpty
            ? firebaseBookingText
            : prefs.getString('bookings_list') ?? '[]';

    final List<Booking> loadedBookings = [];
    try {
      final decoded = jsonDecode(bookingText) as List;
      loadedBookings.addAll(
        decoded
            .map((e) => Booking.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
      );
    } catch (_) {
      loadedBookings.clear();
    }

    await prefs.setString(
      'bookings_list',
      jsonEncode(loadedBookings.map((e) => e.toMap()).toList()),
    );

    setState(() {
      bookings.clear();
      bookings.addAll(loadedBookings);

      for (int i = 0; i < bookings.length; i++) {
        bookings[i].contactNumber = getSavedPhone(bookings[i], i);
      }
    });
  }

  Future<void> saveBookingsData() async {
    final prefs = await SharedPreferences.getInstance();
    final text = jsonEncode(bookings.map((e) => e.toMap()).toList());
    await prefs.setString('bookings_list', text);
    await saveFirebaseAppData({'bookings_list': text});
  }

  Future<void> loadSavedExtraData() async {
    final prefs = await SharedPreferences.getInstance();
    final firebaseData = await getFirebaseAppData();

    String getSavedText(String key, String defaultValue) {
      final value = firebaseData[key];
      if (value is String && value.isNotEmpty) return value;
      return prefs.getString(key) ?? defaultValue;
    }

    final maintenanceText = getSavedText('maintenance_list', '[]');
    final driverPaymentText = getSavedText('driver_payment_list', '[]');
    final firebaseNotification = firebaseData['notification_booking_keys'];
    final notificationText = firebaseNotification is List
        ? firebaseNotification.map((e) => e.toString()).toList()
        : prefs.getStringList('notification_booking_keys') ?? [];
    final notificationTimeText =
        getSavedText('notification_booking_times', '{}');
    final phoneText = getSavedText('booking_phone_numbers', '{}');

    await prefs.setString('maintenance_list', maintenanceText);
    await prefs.setString('driver_payment_list', driverPaymentText);
    await prefs.setStringList('notification_booking_keys', notificationText);
    await prefs.setString('notification_booking_times', notificationTimeText);
    await prefs.setString('booking_phone_numbers', phoneText);

    List<dynamic> safeDecodeList(String text) {
      try {
        final decoded = jsonDecode(text);
        return decoded is List ? decoded : [];
      } catch (_) {
        return [];
      }
    }

    Map<String, dynamic> safeDecodeMap(String text) {
      try {
        final decoded = jsonDecode(text);
        return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
      } catch (_) {
        return {};
      }
    }

    setState(() {
      maintenanceList.clear();
      maintenanceList.addAll(
        safeDecodeList(maintenanceText)
            .map((e) => MaintenanceEntry.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
      );

      driverPayments.clear();
      driverPayments.addAll(
        safeDecodeList(driverPaymentText)
            .map(
                (e) => DriverPaymentEntry.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
      );

      notificationBookingKeys.clear();
      notificationBookingKeys
          .addAll(notificationText.map((e) => int.tryParse(e) ?? -1));
      notificationBookingKeys.remove(-1);

      notificationBookingTimes.clear();
      final decodedTimes = safeDecodeMap(notificationTimeText);
      decodedTimes.forEach((key, value) {
        final intKey = int.tryParse(key);
        if (intKey != null) {
          notificationBookingTimes[intKey] = value.toString();
        }
      });

      bookingPhoneNumbers.clear();
      final decodedPhones = safeDecodeMap(phoneText);
      decodedPhones.forEach((key, value) {
        bookingPhoneNumbers[key] = value.toString();
      });

      for (int i = 0; i < bookings.length; i++) {
        bookings[i].contactNumber = getSavedPhone(bookings[i], i);
      }
    });
  }

  Future<void> saveMaintenanceData() async {
    final prefs = await SharedPreferences.getInstance();
    final text = jsonEncode(maintenanceList.map((e) => e.toMap()).toList());
    await prefs.setString('maintenance_list', text);
    await saveFirebaseAppData({'maintenance_list': text});
  }

  Future<void> saveDriverPaymentData() async {
    final prefs = await SharedPreferences.getInstance();
    final text = jsonEncode(driverPayments.map((e) => e.toMap()).toList());
    await prefs.setString('driver_payment_list', text);
    await saveFirebaseAppData({'driver_payment_list': text});
  }

  Future<void> saveNotificationData() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = notificationBookingKeys.map((e) => e.toString()).toList();
    final times = jsonEncode(notificationBookingTimes.map(
      (key, value) => MapEntry(key.toString(), value),
    ));

    await prefs.setStringList('notification_booking_keys', keys);
    await prefs.setString('notification_booking_times', times);

    await saveFirebaseAppData({
      'notification_booking_keys': keys,
      'notification_booking_times': times,
    });
  }

  String cleanPhone(String phone) {
    String cleaned = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleaned.length == 10) {
      cleaned = '91$cleaned';
    }
    return cleaned;
  }

  String bookingIdentityKey(Booking b) {
    return 'identity_${b.customerName.trim().toLowerCase()}|${b.pickup.trim().toLowerCase()}|${b.drop.trim().toLowerCase()}|${b.vehicleNo.trim().toLowerCase()}|${b.driverName.trim().toLowerCase()}|${b.date.toIso8601String()}';
  }

  String bookingPhoneKey(Booking b, int index) {
    if (b.id != null) return 'id_${b.id}';
    return bookingIdentityKey(b);
  }

  String getSavedPhone(Booking b, int index) {
    final idPhone = b.id == null ? null : bookingPhoneNumbers['id_${b.id}'];
    final identityPhone = bookingPhoneNumbers[bookingIdentityKey(b)];
    return (idPhone ?? identityPhone ?? b.contactNumber).trim();
  }

  Future<void> saveBookingPhone(Booking booking, int index) async {
    final phone = booking.contactNumber.trim();
    if (phone.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    bookingPhoneNumbers[bookingPhoneKey(booking, index)] = phone;
    bookingPhoneNumbers[bookingIdentityKey(booking)] = phone;

    final text = jsonEncode(bookingPhoneNumbers);
    await prefs.setString('booking_phone_numbers', text);
    await saveFirebaseAppData({'booking_phone_numbers': text});
  }

  Future<void> openWhatsAppReminder(Booking b) async {
    String phone = b.contactNumber.replaceAll(RegExp(r'[^0-9]'), '');

    if (phone.length == 10) {
      phone = '91$phone';
    }

    if (phone.isEmpty || phone.length < 12) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Valid mobile number add kara (10 digit).'),
        ),
      );
      return;
    }

    final message = Uri.encodeComponent(
      '🚗 FleetLedger Payment Reminder\n\n'
      '👤 Customer: ${b.customerName}\n'
      '📍 Trip: ${b.pickup} → ${b.drop}\n'
      '🚘 Vehicle Number: ${b.vehicleNo}\n'
      '💰 Pending Amount: ₹${b.pendingAmount.toStringAsFixed(0)}\n\n'
      'Kindly complete your payment at the earliest.\n\n'
      'Thank you 🙏\n'
      '- FleetLedger',
    );

    final Uri url = Uri.parse('https://wa.me/$phone?text=$message');

    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp open nahi hot')),
      );
    }
  }

  Future<void> openWhatsAppPaid(Booking b) async {
    String phone = b.contactNumber.replaceAll(RegExp(r'[^0-9]'), '');

    if (phone.length == 10) {
      phone = '91$phone';
    }

    if (phone.isEmpty || phone.length < 12) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Valid mobile number add kara (10 digit).'),
        ),
      );
      return;
    }

    final message = Uri.encodeComponent(
      '🚗 FleetLedger Payment Received\n\n'
      'Hello ${b.customerName},\n\n'
      'Tumcha payment received zala aahe.\n'
      '📍 Trip: ${b.pickup} → ${b.drop}\n'
      '🚘 Vehicle Number: ${b.vehicleNo}\n'
      '💰 Total Amount: ₹${b.totalAmount.toStringAsFixed(0)}\n'
      '✅ Paid Amount: ₹${b.paidAmount.toStringAsFixed(0)}\n\n'
      'Thank you for your payment 🙏\n'
      '- FleetLedger',
    );

    final Uri url = Uri.parse('https://wa.me/$phone?text=$message');

    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp open nahi hot')),
      );
    }
  }

  int bookingKey(Booking b, int index) {
    return b.id ?? index;
  }

  void checkTomorrowNotificationBookings() {
    if (!mounted || bookings.isEmpty || notificationBookingKeys.isEmpty) return;

    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final list = bookings.asMap().entries.where((entry) {
      final b = entry.value;
      final key = bookingKey(b, entry.key);
      return notificationBookingKeys.contains(key) &&
          b.date.year == tomorrow.year &&
          b.date.month == tomorrow.month &&
          b.date.day == tomorrow.day;
    }).toList();

    if (list.isEmpty) return;

    Future.delayed(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Tomorrow Booking Reminder'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: list
                .map((entry) => Text(
                      'Booking No ${entry.key + 1}: ${entry.value.customerName} - ${entry.value.pickup} → ${entry.value.drop} | Time: ${notificationBookingTimes[bookingKey(entry.value, entry.key)] ?? 'Not set'}',
                    ))
                .toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            )
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      dashboardPage(),
      addBookingPage(),
      profilePage(),
    ];

    return Scaffold(
      backgroundColor: const Color(0xfff4f1ff),
      appBar: AppBar(
        title: const Text(
          'FleetLedger',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: pages[selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (i) {
          setState(() => selectedIndex = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle),
            label: 'Booking',
          ),
          NavigationDestination(
            icon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget dashboardPage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Colors.pinkAccent, Colors.redAccent],
            ),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'My Profile',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Travel Business Dashboard',
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  profileCard('All Booking', bookings.length.toString(),
                      Icons.car_rental),
                  profileCard('Total ₹', totalPayment.toStringAsFixed(0),
                      Icons.payments),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  profileCard('Pending ₹', pendingPayment.toStringAsFixed(0),
                      Icons.pending_actions),
                  profileCard(
                      'Paid ₹', paidPayment.toStringAsFixed(0), Icons.verified),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'All Bookings',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        if (bookings.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(30),
              child: Text('Ajun booking add keli nahi.'),
            ),
          ),
        ...bookings.asMap().entries.map(
              (entry) => bookingCard(entry.value, entry.key + 1),
            ),
      ],
    );
  }

  Widget profileCard(String title, String value, IconData icon) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.18),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(color: Colors.white70),
            ),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget bookingCard(Booking b, int number) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: b.isPaid ? Colors.green : Colors.orange,
          child: Icon(
            b.isPaid ? Icons.check : Icons.pending,
            color: Colors.white,
          ),
        ),
        title: Text(
          b.customerName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${b.pickup} → ${b.drop}\nVehicle: ${b.vehicleNo} | Driver: ${b.driverName}',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Colors.greenAccent,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$number',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '₹${b.pendingAmount.toStringAsFixed(0)}',
              style: TextStyle(
                color: b.isPaid ? Colors.green : Colors.red,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        onTap: () => showBookingDetails(b),
      ),
    );
  }

  void showBookingDetails(Booking b) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(
            children: [
              Text(
                b.customerName,
                style:
                    const TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              detail('Mobile Number',
                  b.contactNumber.isEmpty ? 'Not added' : b.contactNumber),
              detail('Pickup', b.pickup),
              detail('Drop', b.drop),
              detail('Vehicle Number', b.vehicleNo),
              detail('Driver Name', b.driverName),
              detail('Total Amount', '₹${b.totalAmount}'),
              detail('Paid Amount', '₹${b.paidAmount}'),
              detail('Pending Amount', '₹${b.pendingAmount}'),
              detail('Date', DateFormat('dd-MM-yyyy').format(b.date)),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: b.isPaid ? null : () => openWhatsAppReminder(b),
                icon: const Icon(Icons.message),
                label: const Text('WhatsApp Payment Reminder'),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: b.isPaid ? () => openWhatsAppPaid(b) : null,
                icon: const Icon(Icons.check_circle),
                label: const Text('Send Payment Received Message'),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  editBooking(b);
                },
                icon: const Icon(Icons.edit),
                label: const Text('Edit Booking'),
              )
            ],
          ),
        );
      },
    );
  }

  Widget detail(String title, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.pinkAccent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Text(value),
        ],
      ),
    );
  }

  Widget addBookingPage() {
    return BookingForm(
      onSave: (booking) async {
        booking.id ??= DateTime.now().millisecondsSinceEpoch;

        setState(() {
          bookings.add(booking);
          selectedIndex = 0;
        });

        final index = bookings.length - 1;
        await saveBookingPhone(bookings[index], index);
        await saveBookingsData();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Booking save zali.')),
          );
        }
      },
    );
  }

  void editBooking(Booking oldBooking) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Edit Booking')),
          body: BookingForm(
            oldBooking: oldBooking,
            onSave: (booking) {},
          ),
        ),
      ),
    );

    if (result is Booking) {
      final index = bookings.indexWhere((b) => b.id == result.id);
      if (index != -1) {
        setState(() {
          bookings[index] = result;
          selectedIndex = 0;
        });
        await saveBookingPhone(bookings[index], index);
      } else {
        setState(() {
          bookings.add(result);
          selectedIndex = 0;
        });
        await saveBookingPhone(result, bookings.length - 1);
      }

      await saveBookingsData();
    }
  }

  Widget profileOption(String title, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: detail(title, value),
    );
  }

  Widget customerDetail(String title, String value) {
    return profileOption(title, value, showAllCustomers);
  }

  Widget vehicleDetail(String title, String value) {
    return profileOption(title, value, showAllVehicles);
  }

  Widget driverDetail(String title, String value) {
    return profileOption(title, value, showAllDrivers);
  }

  Widget profilePage() {
    return buildProfile();
  }

  void showAllCustomers() {
    final customers = {
      for (var b in bookings)
        b.customerName.trim().toLowerCase(): b.customerName.trim()
    }.values.toList();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'All Customers',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...customers.map((name) {
              final customerBookings = bookings
                  .asMap()
                  .entries
                  .where((entry) =>
                      entry.value.customerName.trim().toLowerCase() ==
                      name.toLowerCase())
                  .toList();

              final numbers =
                  customerBookings.map((entry) => entry.key + 1).join(', ');

              return ListTile(
                leading: Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${customerBookings.length}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(name),
                subtitle: Text('Booking No: $numbers'),
                onTap: () {
                  final list =
                      customerBookings.map((entry) => entry.value).toList();
                  showBookingList('Customer: $name', list);
                },
              );
            }),
          ],
        );
      },
    );
  }

  void showAllVehicles() {
    final vehicles = {
      for (var b in bookings)
        b.vehicleNo.trim().toLowerCase(): b.vehicleNo.trim()
    }.values.toList();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'All Vehicles',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...vehicles.map((vehicleNo) {
              final vehicleBookings = bookings
                  .asMap()
                  .entries
                  .where((entry) =>
                      entry.value.vehicleNo.trim().toLowerCase() ==
                      vehicleNo.toLowerCase())
                  .toList();

              final numbers =
                  vehicleBookings.map((entry) => entry.key + 1).join(', ');

              return ListTile(
                leading: Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${vehicleBookings.length}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(vehicleNo),
                subtitle: Text('Booking No: $numbers'),
                onTap: () {
                  final list =
                      vehicleBookings.map((entry) => entry.value).toList();
                  showBookingList('Vehicle: $vehicleNo', list);
                },
              );
            }),
          ],
        );
      },
    );
  }

  void showAllDrivers() {
    final drivers = {
      for (var b in bookings)
        b.driverName.trim().toLowerCase(): b.driverName.trim()
    }.values.toList();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'All Drivers',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...drivers.map((driverName) {
              final driverBookings = bookings
                  .asMap()
                  .entries
                  .where((entry) =>
                      entry.value.driverName.trim().toLowerCase() ==
                      driverName.toLowerCase())
                  .toList();

              final numbers =
                  driverBookings.map((entry) => entry.key + 1).join(', ');

              return ListTile(
                leading: Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${driverBookings.length}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(driverName),
                subtitle: Text('Booking No: $numbers'),
                onTap: () {
                  final list =
                      driverBookings.map((entry) => entry.value).toList();
                  showBookingList('Driver: $driverName', list);
                },
              );
            }),
          ],
        );
      },
    );
  }

  Widget buildProfile() {
    final Map<String, int> vehicleCount = {};
    final Map<String, int> driverCount = {};

    final uniqueCustomers = {
      for (var b in bookings)
        b.customerName.trim().toLowerCase(): b.customerName.trim()
    }.values.toList();

    for (var b in bookings) {
      vehicleCount[b.vehicleNo] = (vehicleCount[b.vehicleNo] ?? 0) + 1;
      driverCount[b.driverName] = (driverCount[b.driverName] ?? 0) + 1;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const CircleAvatar(
          radius: 45,
          backgroundColor: Colors.greenAccent,
          child: Icon(Icons.person, size: 50, color: Colors.white),
        ),
        const SizedBox(height: 12),
        const Center(
          child: Text(
            'My Profile',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 20),
        detail('All Booking', bookings.length.toString()),
        detail('Total Payment', '₹${totalPayment.toStringAsFixed(0)}'),
        detail('Paid Amount', '₹${paidPayment.toStringAsFixed(0)}'),
        detail('Pending Amount', '₹${pendingPayment.toStringAsFixed(0)}'),
        detail('Total Customer', uniqueCustomers.length.toString()),
        customerDetail('Customer Details', 'Tap to view'),
        detail('Total Vehicle', vehicleCount.length.toString()),
        vehicleDetail('Vehicle Details', 'Tap to view'),
        detail('Total Driver', driverCount.length.toString()),
        driverDetail('Driver Details', 'Tap to view'),
        profileOption(
            'Notification',
            '${notificationBookingKeys.length} Active',
            showNotificationOptions),
        profileOption('Maintenance', '₹${totalMaintenance.toStringAsFixed(0)}',
            showMaintenanceOptions),
        profileOption(
            'Driver Payment', 'Tap to view', showDriverPaymentOptions),
        profileOption('Logout', 'Tap to logout', logoutUser),
      ],
    );
  }

  void showNotificationOptions() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, bottomSetState) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Notification Booking',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                    'Booking var click kara, clock select kara, mag ON/OFF kara.'),
                const SizedBox(height: 10),
                if (bookings.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Ajun booking nahi.'),
                  ),
                ...bookings.asMap().entries.map((entry) {
                  final b = entry.value;
                  final key = bookingKey(b, entry.key);
                  final isOn = notificationBookingKeys.contains(key);
                  final time = notificationBookingTimes[key] ?? 'Time set nahi';

                  return ListTile(
                    leading: Icon(
                      isOn
                          ? Icons.notifications_active
                          : Icons.notifications_off,
                      color: isOn ? Colors.green : Colors.grey,
                    ),
                    title:
                        Text('Booking No ${entry.key + 1} - ${b.customerName}'),
                    subtitle: Text(
                      '${DateFormat('dd-MM-yyyy').format(b.date)} | ${b.pickup} → ${b.drop}\n'
                      'Clock: $time | ${isOn ? 'ON' : 'OFF'}',
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () async {
                      await showNotificationClockDialog(
                        b,
                        entry.key,
                        bottomSetState,
                      );
                    },
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> showNotificationClockDialog(
    Booking booking,
    int index,
    void Function(void Function()) bottomSetState,
  ) async {
    final key = bookingKey(booking, index);
    bool isOn = notificationBookingKeys.contains(key);
    String selectedTime = notificationBookingTimes[key] ?? 'Time set nahi';

    await showDialog(
      context: context,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            return AlertDialog(
              title: Text('Booking No ${index + 1}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('👤 Customer: ${booking.customerName}'),
                  Text('📍 Trip: ${booking.pickup} → ${booking.drop}'),
                  Text(
                      '💰 Pending: ₹${booking.pendingAmount.toStringAsFixed(0)}'),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.now(),
                      );

                      if (picked != null && mounted) {
                        dialogSetState(() {
                          selectedTime = picked.format(context);
                        });
                      }
                    },
                    icon: const Icon(Icons.access_time),
                    label: Text(selectedTime == 'Time set nahi'
                        ? 'Set Notification Clock'
                        : selectedTime),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isOn,
                    title: const Text('Notification'),
                    subtitle: Text(isOn ? 'ON' : 'OFF'),
                    onChanged: (value) {
                      dialogSetState(() => isOn = value);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    setState(() {
                      if (isOn) {
                        notificationBookingKeys.add(key);
                        if (selectedTime != 'Time set nahi') {
                          notificationBookingTimes[key] = selectedTime;
                        }
                      } else {
                        notificationBookingKeys.remove(key);
                        notificationBookingTimes.remove(key);
                      }
                    });

                    bottomSetState(() {});
                    await saveNotificationData();

                    if (mounted) Navigator.pop(context);
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void showMaintenanceOptions() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, bottomSetState) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Maintenance',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Text(
                      'Total ₹${totalMaintenance.toStringAsFixed(0)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () async {
                    await showAddMaintenanceDialog();
                    bottomSetState(() {});
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
                const SizedBox(height: 12),
                if (maintenanceList.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Ajun maintenance add keleli nahi.'),
                  ),
                ...maintenanceList.reversed.map((m) => ListTile(
                      leading: const Icon(Icons.build),
                      title: Text(
                          '${m.type} - ${m.vehicleNo.isEmpty ? 'Vehicle' : m.vehicleNo}'),
                      subtitle: Text(DateFormat('dd-MM-yyyy').format(m.date)),
                      trailing: Text('₹${m.amount.toStringAsFixed(0)}'),
                    )),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> showAddMaintenanceDialog() async {
    String type = 'Servicing';
    final vehicleController = TextEditingController();
    final amountController = TextEditingController();
    DateTime date = DateTime.now();

    await showDialog(
      context: context,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            return AlertDialog(
              title: const Text('Add Maintenance'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: type,
                      items: const [
                        DropdownMenuItem(
                            value: 'Servicing', child: Text('Servicing')),
                        DropdownMenuItem(value: 'Other', child: Text('Other')),
                      ],
                      onChanged: (value) {
                        if (value != null) dialogSetState(() => type = value);
                      },
                      decoration: const InputDecoration(labelText: 'Type'),
                    ),
                    TextField(
                      controller: vehicleController,
                      textCapitalization: TextCapitalization.characters,
                      decoration:
                          const InputDecoration(labelText: 'Vehicle Number'),
                    ),
                    TextField(
                      controller: amountController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Amount'),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                          initialDate: date,
                        );
                        if (picked != null) dialogSetState(() => date = picked);
                      },
                      icon: const Icon(Icons.calendar_month),
                      label: Text(DateFormat('dd-MM-yyyy').format(date)),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final amount = double.tryParse(amountController.text) ?? 0;
                    if (amount <= 0) return;
                    setState(() {
                      maintenanceList.add(
                        MaintenanceEntry(
                          type: type,
                          vehicleNo: vehicleController.text.trim(),
                          amount: amount,
                          date: date,
                        ),
                      );
                    });
                    await saveMaintenanceData();
                    if (mounted) Navigator.pop(context);
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void showDriverPaymentOptions() {
    final drivers = {
      for (var b in bookings)
        b.driverName.trim().toLowerCase(): b.driverName.trim(),
      for (var p in driverPayments)
        p.driverName.trim().toLowerCase(): p.driverName.trim(),
    }.values.where((name) => name.trim().isNotEmpty).toList();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, bottomSetState) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Driver Payment',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                if (drivers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Driver add kele nahi.'),
                  ),
                ...drivers.map((driverName) {
                  final total = driverTotal(driverName);
                  return ListTile(
                    leading: const Icon(Icons.person),
                    title: Text(driverName),
                    subtitle: Text('₹${total.toStringAsFixed(0)}'),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () async {
                      await showDriverPaymentDetail(driverName);
                      bottomSetState(() {});
                    },
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  double driverTotal(String driverName) {
    return driverPayments
        .where((p) =>
            p.driverName.trim().toLowerCase() ==
            driverName.trim().toLowerCase())
        .fold(0, (sum, p) => sum + p.amount);
  }

  Future<void> showDriverPaymentDetail(String driverName) async {
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, bottomSetState) {
            final list = driverPayments
                .where((p) =>
                    p.driverName.trim().toLowerCase() ==
                    driverName.trim().toLowerCase())
                .toList();
            final total = driverTotal(driverName);

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        driverName,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Text('Total ₹${total.toStringAsFixed(0)}'),
                  ],
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () async {
                    await showAddDriverPaymentDialog(driverName);
                    bottomSetState(() {});
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add Payment'),
                ),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Payment add keleli nahi.'),
                  ),
                ...list.reversed.map((p) => ListTile(
                      leading: const Icon(Icons.payments),
                      title: Text('₹${p.amount.toStringAsFixed(0)}'),
                      subtitle: Text(DateFormat('dd-MM-yyyy').format(p.date)),
                    )),
              ],
            );
          },
        );
      },
    );
    setState(() {});
  }

  Future<void> showAddDriverPaymentDialog(String driverName) async {
    final amountController = TextEditingController();
    DateTime date = DateTime.now();

    await showDialog(
      context: context,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            return AlertDialog(
              title: Text('Add Payment - $driverName'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: amountController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Amount'),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                        initialDate: date,
                      );
                      if (picked != null) dialogSetState(() => date = picked);
                    },
                    icon: const Icon(Icons.calendar_month),
                    label: Text(DateFormat('dd-MM-yyyy').format(date)),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final amount = double.tryParse(amountController.text) ?? 0;
                    if (amount <= 0) return;
                    setState(() {
                      driverPayments.add(
                        DriverPaymentEntry(
                          driverName: driverName,
                          amount: amount,
                          date: date,
                        ),
                      );
                    });
                    await saveDriverPaymentData();
                    if (mounted) Navigator.pop(context);
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void showListByVehicle(String vehicleNo) {
    final list = bookings.where((b) => b.vehicleNo == vehicleNo).toList();
    showBookingList('Vehicle: $vehicleNo', list);
  }

  void showListByDriver(String driverName) {
    final list = bookings.where((b) => b.driverName == driverName).toList();
    showBookingList('Driver: $driverName', list);
  }

  void showBookingList(String title, List<Booking> list) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...list.asMap().entries.map(
                  (entry) => bookingCard(entry.value, entry.key + 1),
                ),
          ],
        );
      },
    );
  }
}

class BookingForm extends StatefulWidget {
  final Function(Booking) onSave;
  final Booking? oldBooking;

  const BookingForm({
    super.key,
    required this.onSave,
    this.oldBooking,
  });

  @override
  State<BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends State<BookingForm> {
  final customer = TextEditingController();
  final phone = TextEditingController();
  final pickup = TextEditingController();
  final drop = TextEditingController();
  final vehicle = TextEditingController();
  final driver = TextEditingController();
  final total = TextEditingController();
  final paid = TextEditingController();

  DateTime selectedDate = DateTime.now();

  @override
  void initState() {
    super.initState();

    final old = widget.oldBooking;
    if (old != null) {
      customer.text = old.customerName;
      phone.text = old.contactNumber;
      pickup.text = old.pickup;
      drop.text = old.drop;
      vehicle.text = old.vehicleNo;
      driver.text = old.driverName;
      total.text = old.totalAmount.toStringAsFixed(0);
      paid.text = old.paidAmount.toStringAsFixed(0);
      selectedDate = old.date;
    }
  }

  @override
  void dispose() {
    customer.dispose();
    phone.dispose();
    pickup.dispose();
    drop.dispose();
    vehicle.dispose();
    driver.dispose();
    total.dispose();
    paid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text(
          widget.oldBooking == null ? 'Add Booking' : 'Edit Booking',
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        input('Customer Name', customer),
        input('Mobile Number', phone, number: true),
        input('Pickup Location', pickup),
        input('Drop Location', drop),
        input('Vehicle Number', vehicle),
        input('Driver Name', driver),
        input('Total Amount', total, number: true),
        input('Paid Amount', paid, number: true),
        const SizedBox(height: 10),
        ElevatedButton.icon(
          onPressed: pickDate,
          icon: const Icon(Icons.calendar_month),
          label: Text(DateFormat('dd-MM-yyyy').format(selectedDate)),
        ),
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: saveBooking,
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.all(16),
            backgroundColor: Colors.pinkAccent,
            foregroundColor: Colors.white,
          ),
          child: Text(widget.oldBooking == null ? 'Save Booking' : 'Update'),
        ),
      ],
    );
  }

  Widget input(
    String label,
    TextEditingController controller, {
    bool number = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        textCapitalization: TextCapitalization.words,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }

  void clearForm() {
    customer.clear();
    phone.clear();
    pickup.clear();
    drop.clear();
    vehicle.clear();
    driver.clear();
    total.clear();
    paid.clear();
    setState(() {
      selectedDate = DateTime.now();
    });
  }

  void pickDate() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: selectedDate,
    );

    if (date != null) {
      setState(() => selectedDate = date);
    }
  }

  Future<void> saveBooking() async {
    final totalAmount = double.tryParse(total.text) ?? 0;
    final paidAmount = double.tryParse(paid.text) ?? 0;

    if (customer.text.trim().isEmpty ||
        pickup.text.trim().isEmpty ||
        drop.text.trim().isEmpty ||
        totalAmount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Required details barobar bhara.')),
      );
      return;
    }

    if (paidAmount > totalAmount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Paid amount total amount peksha jast nako.')),
      );
      return;
    }

    final booking = Booking(
      id: widget.oldBooking?.id,
      customerName: cap(customer.text.trim()),
      contactNumber: phone.text.trim(),
      pickup: cap(pickup.text.trim()),
      drop: cap(drop.text.trim()),
      vehicleNo: vehicle.text.trim().toUpperCase(),
      driverName: cap(driver.text.trim()),
      totalAmount: totalAmount,
      paidAmount: paidAmount,
      date: selectedDate,
    );

    if (widget.oldBooking == null) {
      await widget.onSave(booking);
      clearForm();
    } else {
      widget.onSave(booking);
      Navigator.pop(context, booking);
    }
  }
}
