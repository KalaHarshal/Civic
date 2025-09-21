import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;

class UserProvider with ChangeNotifier {
  auth.User? _user;
  String? _name;
  String? _email;

  // Getter for the Firebase Auth user object
  auth.User? get user => _user;

  // Getter for the user's profile name
  String? get name => _name;

  // Getter for the user's profile email
  String? get email => _email;

  // Method to set the authenticated user from Firebase
  void setAuthUser(auth.User? newUser) {
    _user = newUser;
    notifyListeners();
  }

  // Method to set/update the user's profile data (name and email)
  void setUser({String? name, String? email}) {
    if (name != null) {
      _name = name;
    }
    if (email != null) {
      _email = email;
    }
    notifyListeners();
  }
}
