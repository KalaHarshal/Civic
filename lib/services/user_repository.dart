// filepath: lib/services/user_repository.dart
import 'package:firebase_database/firebase_database.dart';

class UserRepository {
  final DatabaseReference _usersRef = FirebaseDatabase.instance.ref("users");

  Future<void> saveUserProfile({
    required String userId,
    required String name,
    required String email,
    required String phone,
  }) {
    return _usersRef.child(userId).set({
      'name': name,
      'email': email,
      'phone': phone,
    });
  }
}
