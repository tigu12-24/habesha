import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UserProfile {
  final String id;
  final String username;
  final String email;
  final String? phoneNumber;
  final String? status;
  final String? profilePicture;
  final DateTime? lastSeen;

  UserProfile({
    required this.id,
    required this.username,
    required this.email,
    this.phoneNumber,
    this.status,
    this.profilePicture,
    this.lastSeen,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['_id'] ?? json['id'],
      username: json['username'],
      email: json['email'],
      phoneNumber: json['phoneNumber'],
      status: json['status'],
      profilePicture: json['profilePicture'],
      lastSeen: json['lastSeen'] != null ? DateTime.parse(json['lastSeen']) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'email': email,
      'phoneNumber': phoneNumber,
      'status': status,
      'profilePicture': profilePicture,
      'lastSeen': lastSeen?.toIso8601String(),
    };
  }
  
  UserProfile copyWith({
    String? id,
    String? username,
    String? email,
    String? phoneNumber,
    String? status,
    String? profilePicture,
    DateTime? lastSeen,
  }) {
    return UserProfile(
      id: id ?? this.id,
      username: username ?? this.username,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      status: status ?? this.status,
      profilePicture: profilePicture ?? this.profilePicture,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

class ProfileService {
  static const String baseUrl = 'http://localhost:4000';
  
  // Get user profile
  static Future<UserProfile> getUserProfile(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    
    // First, get all users
    final usersUrl = Uri.parse('$baseUrl/users');
    
    try {
      final response = await http.get(
        usersUrl,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );
      
      if (response.statusCode == 200) {
        final List<dynamic> users = jsonDecode(response.body);
        final userData = users.firstWhere(
          (user) => user['_id'] == userId,
          orElse: () => throw Exception('User not found'),
        );
        
        return UserProfile.fromJson(userData);
      } else {
        throw Exception('Failed to load profile: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Failed to connect to server: $e');
    }
  }
  
  // Update user profile
  static Future<UserProfile> updateProfile(String userId, Map<String, dynamic> updates) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    
    // Since we don't have a direct update endpoint, we'll need to implement this
    // based on the available endpoints. For now, we'll just update the local state.
    // In a real app, you would make a PUT request to update the user.
    
    // Simulate API call
    await Future.delayed(const Duration(milliseconds: 500));
    
    // Get current user data
    final currentUser = await getUserProfile(userId);
    
    // Merge updates with current data
    final updatedData = {
      ...currentUser.toJson(),
      ...updates,
    };
    
    return UserProfile.fromJson(updatedData);
  }
  
  // Upload profile picture
  static Future<String> uploadProfilePicture(File imageFile) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    
    // Since we don't have a direct upload endpoint, we'll simulate the upload
    // In a real app, you would use the actual upload endpoint
    
    // Simulate upload delay
    await Future.delayed(const Duration(seconds: 1));
    
    // Return a mock URL - in a real app, this would come from the server
    return 'https://ui-avatars.com/api/?name=User&background=random';
  }
  
  // Delete profile picture
  static Future<void> deleteProfilePicture() async {
    // Simulate API call
    await Future.delayed(const Duration(milliseconds: 500));
    
    // In a real app, you would make a DELETE request to remove the profile picture
    // For now, we'll just complete the future
  }
}
