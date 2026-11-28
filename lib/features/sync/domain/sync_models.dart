import 'package:flutter/foundation.dart';

/// Cloud sync and local backup status.
enum SyncStatus { idle, syncing, success, error }

/// Current state of the cloud sync feature.
@immutable
class SyncState {
  const SyncState({
    this.status = SyncStatus.idle,
    this.lastSyncAt,
    this.errorMessage,
    this.userId,
    this.email,
    this.isAuthenticated = false,
  });

  final SyncStatus status;
  final DateTime? lastSyncAt;
  final String? errorMessage;
  final String? userId;
  final String? email;
  final bool isAuthenticated;

  SyncState copyWith({
    SyncStatus? status,
    DateTime? lastSyncAt,
    String? errorMessage,
    String? userId,
    String? email,
    bool? isAuthenticated,
  }) {
    return SyncState(
      status: status ?? this.status,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      errorMessage: errorMessage,
      userId: userId ?? this.userId,
      email: email ?? this.email,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
    );
  }
}
