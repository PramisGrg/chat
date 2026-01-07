import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart' as matrix;
import "../manager/matrix_client_manager.dart";
import 'login_page.dart';
import 'chat_page.dart';

class RoomListPage extends StatefulWidget {
  const RoomListPage({super.key});

  @override
  State<RoomListPage> createState() => _RoomListPageState();
}

class _RoomListPageState extends State<RoomListPage> {
  final _manager = MatrixClientManager();
  final _joinRoomController = TextEditingController();
  final _createRoomNameController = TextEditingController();
  final _createRoomTopicController = TextEditingController();
  final _recoveryKeyController = TextEditingController();
  matrix.Client? _client;
  bool _isJoiningRoom = false;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _initClient();
  }

  Future<void> _initClient() async {
    debugPrint("I am running");
    try {
      _client = await _manager.client;
      if (_client == null) return;

      final restored = await _manager.restoreCredentials();
      if (!restored) {
        debugPrint('❌ No stored credentials');
        return;
      }

      debugPrint("Encryption enabled ${_client!.encryptionEnabled}");

      _client!.onSync.stream.listen((matrix.SyncUpdate update) {
        if (!mounted) return;
        debugPrint('🔄 Sync update received');
        setState(() {});
      });

      if (_client!.userID == null || _client!.accessToken == null) {
        debugPrint('❌ Client not logged in');
        return;
      }

      await _client!.oneShotSync();

      _client!.sync();

      _checkAndSetupEncryption();

      if (mounted) setState(() {});
    } catch (e, st) {
      debugPrint('❌ Init error: $e\n$st');
    }
  }

  Future<void> _checkAndSetupEncryption() async {
    try {
      if (_client?.encryption != null) {
        // Enable encryption key manager if not already enabled
        if (_client!.encryption!.keyManager.enabled == false) {
          _client!.encryption!.keyManager;
          debugPrint('🔐 Encryption key manager enabled');
        }

        // Check if cross-signing needs setup
        final crossSigning = _client!.encryption?.crossSigning;
        if (crossSigning != null) {
          final isSetup = await crossSigning.isCached();
          if (!isSetup) {
            debugPrint('⚠️ Cross-signing not set up yet');
          } else {
            debugPrint('✅ Cross-signing is set up');
          }
        }
      }
    } catch (e) {
      debugPrint('Encryption check error: $e');
    }
  }

  // Handle room tap - join if invited, otherwise open chat
  Future<void> _handleRoomTap(matrix.Room room) async {
    if (room.membership == matrix.Membership.invite) {
      final shouldJoin = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Room Invite'),
          content: Text(
            'You have been invited to join "${room.getLocalizedDisplayname()}". Do you want to accept?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Decline'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Accept'),
            ),
          ],
        ),
      );

      if (shouldJoin != true) return;

      try {
        setState(() => _isJoiningRoom = true);

        final client = room.client;

        // ✅ CORRECT way to join invited rooms
        await client.joinRoom(room.id);

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Joined "${room.getLocalizedDisplayname()}"'),
            backgroundColor: Colors.green,
          ),
        );

        // Give sync a moment to hydrate the room
        await Future.delayed(const Duration(milliseconds: 300));

        final joinedRoom = client.rooms.firstWhere(
          (r) => r.id == room.id,
          orElse: () => room,
        );

        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ChatPage(room: joinedRoom)),
        );
      } catch (e, st) {
        debugPrint('Join room error: $e\n$st');

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to join room: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _isJoiningRoom = false);
        }
      }
    } else {
      // Already joined
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChatPage(room: room)),
      );
    }
  }

  Future<void> _refreshRooms() async {
    if (_client == null) return;

    setState(() => _isRefreshing = true);

    try {
      // Force a sync to get latest rooms
      await _client!.oneShotSync();

      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Rooms refreshed'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error refreshing rooms: $e');
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  Future<void> _autoJoinRoom(String roomId) async {
    if (_client == null) return;

    try {
      // Check if already in the room
      final existingRoom = _client!.rooms.firstWhere(
        (room) => room.id == roomId,
        orElse: () => throw Exception('Not in room'),
      );

      if (existingRoom.id == roomId) {
        debugPrint('Already in room: $roomId');
        return;
      }
    } catch (e) {
      // Room doesn't exist in local list, try to join
      try {
        setState(() => _isJoiningRoom = true);
        await _client!.joinRoom(roomId);
        debugPrint('Successfully joined room: $roomId');
        if (mounted) setState(() {});
      } catch (e) {
        debugPrint('Failed to join room: $e');
      } finally {
        if (mounted) setState(() => _isJoiningRoom = false);
      }
    }
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _manager.logout();
      if (mounted) {
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginPage()));
      }
    }
  }

  Future<void> _showJoinRoomDialog() async {
    return showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Join Room'),
        content: TextField(
          controller: _joinRoomController,
          decoration: const InputDecoration(
            labelText: 'Room ID or Alias',
            hintText: '#room:matrix.org or !roomid:matrix.org',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              try {
                final c = await _manager.client;
                await c.joinRoom(_joinRoomController.text.trim());
                _joinRoomController.clear();
                if (mounted) {
                  Navigator.pop(context);
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Successfully joined room'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to join room: $e')),
                  );
                }
              }
            },
            child: const Text('Join'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateRoomDialog() async {
    bool isEncrypted = true;
    bool isPublic = false;

    return showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create New Room'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _createRoomNameController,
                  decoration: const InputDecoration(
                    labelText: 'Room Name',
                    hintText: 'My Awesome Room',
                    prefixIcon: Icon(Icons.meeting_room),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _createRoomTopicController,
                  decoration: const InputDecoration(
                    labelText: 'Topic (Optional)',
                    hintText: 'What is this room about?',
                    prefixIcon: Icon(Icons.description),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('Encrypted'),
                  subtitle: const Text('Enable end-to-end encryption'),
                  value: isEncrypted,
                  onChanged: (value) {
                    setDialogState(() {
                      isEncrypted = value;
                    });
                  },
                  secondary: const Icon(Icons.lock),
                ),
                SwitchListTile(
                  title: const Text('Public Room'),
                  subtitle: const Text('Anyone can join'),
                  value: isPublic,
                  onChanged: (value) {
                    setDialogState(() {
                      isPublic = value;
                    });
                  },
                  secondary: const Icon(Icons.public),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                _createRoomNameController.clear();
                _createRoomTopicController.clear();
                Navigator.pop(context);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final roomName = _createRoomNameController.text.trim();

                if (roomName.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a room name')),
                  );
                  return;
                }

                try {
                  final c = await _manager.client;

                  final roomId = await c.createRoom(
                    preset: isPublic
                        ? matrix.CreateRoomPreset.publicChat
                        : matrix.CreateRoomPreset.privateChat,
                    visibility: isPublic
                        ? matrix.Visibility.public
                        : matrix.Visibility.private,
                    name: roomName,
                    topic: _createRoomTopicController.text.trim().isEmpty
                        ? null
                        : _createRoomTopicController.text.trim(),
                    initialState: isEncrypted
                        ? [
                            matrix.StateEvent(
                              type: matrix.EventTypes.Encryption,
                              stateKey: '',
                              content: {'algorithm': 'm.megolm.v1.aes-sha2'},
                            ),
                          ]
                        : null,
                  );

                  _createRoomNameController.clear();
                  _createRoomTopicController.clear();

                  if (mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Room "$roomName" created successfully!'),
                        backgroundColor: Colors.green,
                      ),
                    );

                    // Wait for sync to get the new room
                    await Future.delayed(const Duration(milliseconds: 500));
                    setState(() {});

                    // Navigate to the new room
                    final newRoom = c.rooms.firstWhere(
                      (room) => room.id == roomId,
                      orElse: () => c.rooms.first,
                    );
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatPage(room: newRoom),
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Failed to create room: $e'),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                }
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSecuritySetup() async {
    final client = await _manager.client;

    final crossSigning = client.encryption?.crossSigning;

    if (crossSigning == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Encryption not available')));
      return;
    }

    final isSetup = await crossSigning.isCached();

    if (!isSetup) {
      _showEncryptionSetupDialog(client);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Device is already verified!')),
      );
    }
  }

  void _showEncryptionSetupDialog(matrix.Client client) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.security, color: Colors.blue),
            SizedBox(width: 8),
            Text('Set Up Encryption'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your device needs to be verified to send and receive encrypted messages.',
                style: TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 16),
              const Text(
                'Choose an option:',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.blue.withOpacity(0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: const [
                        Icon(Icons.vpn_key, size: 20, color: Colors.blue),
                        SizedBox(width: 8),
                        Text(
                          'Enter Recovery Key',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'If you have a recovery key from another device, enter it below:',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _recoveryKeyController,
                      decoration: InputDecoration(
                        labelText: 'Recovery Key',
                        hintText: 'Enter your recovery key',
                        prefixIcon: const Icon(Icons.password),
                        border: const OutlineInputBorder(),
                        filled: true,
                        fillColor: Colors.white,
                      ),
                      obscureText: true,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.withOpacity(0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: const [
                        Icon(Icons.add_circle, size: 20, color: Colors.orange),
                        SizedBox(width: 8),
                        Text(
                          'Create New Keys',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Generate new encryption keys for this device (this will reset your encryption)',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              _recoveryKeyController.clear();
              Navigator.pop(context);
            },
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _bootstrapNewKeys(client);
            },
            child: const Text('Create New'),
          ),
          FilledButton(
            onPressed: () async {
              final recoveryKey = _recoveryKeyController.text.trim();

              if (recoveryKey.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Please enter a recovery key'),
                    backgroundColor: Colors.orange,
                  ),
                );
                return;
              }

              Navigator.pop(context);
              await _setupEncryption(client);
              _recoveryKeyController.clear();
            },
            child: const Text('Verify'),
          ),
        ],
      ),
    );
  }

  Future<void> _setupEncryption(matrix.Client client) async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );

      client.encryption!.bootstrap(
        onUpdate: (bootstrap) {
          debugPrint('Bootstrap state: ${bootstrap.state}');
        },
      );

      if (!mounted) return;

      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Encryption initialized on this device'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Encryption setup failed: $e')));
    }
  }

  Future<void> _bootstrapNewKeys(matrix.Client client) async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Setting up encryption...'),
                ],
              ),
            ),
          ),
        ),
      );

      // Bootstrap cross-signing
      client.encryption?.bootstrap(
        onUpdate: (bootstrap) {
          debugPrint('Bootstrap update: ${bootstrap.state}');
        },
      );

      if (mounted) {
        Navigator.pop(context); // Close loading dialog

        // Show success with recovery key info
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: Row(
              children: const [
                Icon(Icons.check_circle, color: Colors.green),
                SizedBox(width: 8),
                Text('Encryption Set Up!'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Your device is now verified and ready to send encrypted messages!',
                ),
                SizedBox(height: 12),
                Text(
                  'Important: Make sure to back up your encryption keys in the security settings.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.orange,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Got it'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Close loading dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to set up encryption: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      debugPrint('Error bootstrapping encryption: $e');
    }
  }

  void _showRoomOptionsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Room Options'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle),
              title: const Text('Create New Room'),
              subtitle: const Text('Start a new conversation'),
              onTap: () {
                Navigator.pop(context);
                _showCreateRoomDialog();
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text('Join Existing Room'),
              subtitle: const Text('Join by ID or alias'),
              onTap: () {
                Navigator.pop(context);
                _showJoinRoomDialog();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_client == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    // Get ALL rooms from the client
    final rooms = _client!.rooms;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Rooms (${rooms.length})'),
            Text(_client!.userID ?? '', style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          if (_isJoiningRoom || _isRefreshing)
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.security),
            onPressed: _handleSecuritySetup,
            tooltip: 'Security Setup',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshRooms,
            tooltip: 'Refresh rooms',
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
            tooltip: 'Logout',
          ),
        ],
      ),
      body: rooms.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.forum_outlined,
                    size: 80,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No rooms yet',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text('Create or join a room to get started!'),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _showCreateRoomDialog,
                    icon: const Icon(Icons.add),
                    label: const Text('Create Room'),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _refreshRooms,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh'),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _refreshRooms,
              child: ListView.builder(
                itemCount: rooms.length,
                itemBuilder: (context, index) {
                  final room = rooms[index];
                  final lastEvent = room.lastEvent;
                  final unreadCount = room.notificationCount;

                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: ListTile(
                      leading: Stack(
                        children: [
                          CircleAvatar(
                            backgroundImage: room.avatar != null
                                ? NetworkImage(
                                    room.avatar!
                                        .getThumbnail(
                                          _client!,
                                          width: 48,
                                          height: 48,
                                        )
                                        .toString(),
                                  )
                                : null,
                            child: room.avatar == null
                                ? Text(
                                    room
                                        .getLocalizedDisplayname()
                                        .substring(0, 1)
                                        .toUpperCase(),
                                  )
                                : null,
                          ),
                          if (room.encrypted)
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  color: Colors.green,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.lock,
                                  size: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              room.getLocalizedDisplayname(),
                              style: unreadCount > 0
                                  ? const TextStyle(fontWeight: FontWeight.bold)
                                  : null,
                            ),
                          ),
                          if (room.membership == matrix.Membership.invite)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.orange,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'Invite',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (lastEvent != null)
                            Text(
                              '${lastEvent.senderFromMemoryOrFallback.calcDisplayname()}: ${lastEvent.body}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          const SizedBox(height: 2),
                          Text(
                            '${room.summary.mJoinedMemberCount ?? 0} members',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                      trailing: unreadCount > 0
                          ? CircleAvatar(
                              radius: 12,
                              backgroundColor: Colors.blue,
                              child: Text(
                                '$unreadCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                ),
                              ),
                            )
                          : null,
                      onTap: () => _handleRoomTap(room),
                    ),
                  );
                },
              ),
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showRoomOptionsDialog,
        tooltip: 'Room Options',
        child: const Icon(Icons.add),
      ),
    );
  }

  @override
  void dispose() {
    _joinRoomController.dispose();
    _createRoomNameController.dispose();
    _createRoomTopicController.dispose();
    _recoveryKeyController.dispose();
    super.dispose();
  }
}
