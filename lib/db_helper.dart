import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class DBHelper {
  static Database? _db;

  static Future<Database> get database async {
    if (_db != null) return _db!;

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'travel_owner.db');

    _db = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE bookings(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            customerName TEXT,
            contactNumber TEXT,
            pickup TEXT,
            dropLocation TEXT,
            vehicleNo TEXT,
            driverName TEXT,
            totalAmount REAL,
            paidAmount REAL,
            date TEXT
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE bookings ADD COLUMN contactNumber TEXT',
          );
        }
      },
    );

    return _db!;
  }

  // ✅ INSERT (local + firebase)
  static Future<int> insertBooking(
      Map<String, dynamic> data, String userId) async {
    final db = await database;

    final id = await db.insert('bookings', data);

    // 🔥 Firebase save
    await FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('bookings')
        .doc(id.toString())
        .set(data);

    return id;
  }

  // ✅ GET (Firebase first, then local)
  static Future<List<Map<String, dynamic>>> getBookings(String userId) async {
    final db = await database;

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection('bookings')
          .get();

      final firebaseData = snapshot.docs.map((e) => e.data()).toList();

      // 🔄 Local DB sync
      await db.delete('bookings');

      for (var item in firebaseData) {
        await db.insert('bookings', item);
      }

      return firebaseData;
    } catch (e) {
      // ❗ fallback local
      return await db.query('bookings', orderBy: 'id DESC');
    }
  }

  // ✅ UPDATE (local + firebase)
  static Future<int> updateBooking(
      int id, Map<String, dynamic> data, String userId) async {
    final db = await database;

    final result = await db.update(
      'bookings',
      data,
      where: 'id = ?',
      whereArgs: [id],
    );

    // 🔥 Firebase update
    await FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('bookings')
        .doc(id.toString())
        .update(data);

    return result;
  }
}
