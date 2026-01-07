import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import 'package:intl/intl.dart';
import 'package:matrix/matrix.dart' as matrix;

class ChatPage extends StatefulWidget {
  final Room room;

  const ChatPage({super.key, required this.room});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  matrix.Client? _client;

  Timeline? _timeline;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _canLoadMore = true;
  bool _showEncryptionWarning = false;

  @override
  void initState() {
    super.initState();
    _loadTimeline();
    _scrollController.addListener(_onScroll);
    _checkEncryptionStatus();
  }

  void _checkEncryptionStatus() {
    if (widget.room.encrypted) {
      final encryption = widget.room.client.encryption;
      if (encryption != null && !encryption.keyManager.enabled) {
        setState(() {
          _showEncryptionWarning = true;
        });
      }
    }
  }

  Future<void> _loadTimeline() async {
    debugPrint("I am running");
    debugPrint("Encryption enabled ${_client!.encryptionEnabled}");
    try {
      debugPrint('Loading timeline for room: ${widget.room.id}');
      debugPrint('Room encrypted: ${widget.room.encrypted}');
      debugPrint('Room prev_batch: ${widget.room.prev_batch}');

      // Check encryption status
      if (widget.room.encrypted) {
        debugPrint('Room is encrypted - checking encryption setup...');
        final encryption = widget.room.client.encryption;
        if (encryption != null) {
          debugPrint('Encryption enabled: ${encryption.enabled}');
        } else {
          debugPrint('WARNING: Room is encrypted but encryption is null');
        }
      }

      _timeline = await widget.room.getTimeline(
        onUpdate: () {
          debugPrint('Timeline updated: ${_timeline?.events.length} events');
          if (mounted) {
            setState(() {});
          }
        },
      );

      debugPrint('Timeline loaded, events: ${_timeline?.events.length}');

      // Wait for timeline to populate from cache
      await Future.delayed(const Duration(milliseconds: 300));
      debugPrint('After delay, events: ${_timeline?.events.length}');

      // Request history with better error handling
      if (_timeline != null) {
        if (_timeline!.events.isEmpty && widget.room.prev_batch != null) {
          debugPrint(
            'Requesting history with prev_batch: ${widget.room.prev_batch}',
          );

          try {
            await _timeline!.requestHistory(historyCount: 30);

            debugPrint(
              'History loaded, events: ${_timeline?.events.length}, canLoadMore',
            );

            if (mounted) {
              setState(() {
                _canLoadMore = _timeline!.canRequestHistory;
              });
            }
          } catch (e, stackTrace) {
            debugPrint('History request failed: $e');
            debugPrint('Stack trace: $stackTrace');

            // Try to get messages directly from the API as fallback
            await _fetchMessagesDirectly();
          }
        } else if (_timeline!.events.isEmpty) {
          debugPrint('Timeline empty but no prev_batch available');
        }
      }

      // Set read marker with better error handling
      try {
        final lastEvent = widget.room.lastEvent;
        if (lastEvent != null && lastEvent.eventId.isNotEmpty) {
          // Check if the event is actually in the room
          final eventInRoom = widget.room.getEventById(lastEvent.eventId);
          if (eventInRoom != null) {
            await widget.room.setReadMarker(
              lastEvent.eventId,
              mRead: lastEvent.eventId,
            );
            debugPrint('Read marker set successfully');
          }
        }
      } catch (readMarkerError) {
        debugPrint('Read marker error (non-fatal): $readMarkerError');
      }
    } catch (e, stackTrace) {
      debugPrint('Timeline load error: $e');
      debugPrint('Stack trace: $stackTrace');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // Fallback method to fetch messages directly
  Future<void> _fetchMessagesDirectly() async {
    try {
      debugPrint('Attempting direct message fetch...');

      final response = await widget.room.client.getRoomEvents(
        widget.room.id,
        Direction.b,
        from: widget.room.prev_batch ?? '',
        limit: 30,
      );

      debugPrint('Direct fetch got ${response.chunk.length} events');

      // The timeline should update automatically through sync
      if (response.chunk.isNotEmpty && mounted) {
        setState(() {});
      }
    } catch (e) {
      debugPrint('Direct fetch also failed: $e');
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final position = _scrollController.position;

    if (position.pixels <= position.minScrollExtent + 100) {
      if (!_isLoadingMore && _canLoadMore) {
        _loadMoreMessages();
      }
    }
  }

  Future<void> _loadMoreMessages() async {
    if (_timeline == null || _isLoadingMore || !_canLoadMore) return;

    setState(() => _isLoadingMore = true);

    try {
      await _timeline!.requestHistory(historyCount: 30);

      if (!mounted) return;

      setState(() {
        _canLoadMore = _timeline!.canRequestHistory;
        _isLoadingMore = false;
      });
    } catch (e) {
      debugPrint('History load error: $e');
      if (mounted) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();

    try {
      await widget.room.sendTextEvent(text);

      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Send failed: $e')));
      }
    }
  }

  String _formatTime(DateTime ts) {
    final now = DateTime.now();
    final diff = now.difference(ts);

    if (diff.inDays == 0) {
      return DateFormat('HH:mm').format(ts);
    } else if (diff.inDays == 1) {
      return 'Yesterday ${DateFormat('HH:mm').format(ts)}';
    } else {
      return DateFormat('MMM dd, HH:mm').format(ts);
    }
  }

  Widget _buildBubble(Event event) {
    final isMe = event.senderId == widget.room.client.userID;
    final sender = event.senderFromMemoryOrFallback;

    // Handle encrypted messages that couldn't be decrypted
    String messageText = event.body;
    bool isEncryptionError = false;

    if (event.type == EventTypes.Encrypted) {
      if (event.messageType == MessageTypes.BadEncrypted) {
        messageText = '🔒 Unable to decrypt message';
        isEncryptionError = true;
      } else if (messageText.contains('session key') ||
          messageText.contains('decrypt')) {
        messageText = '🔒 Waiting for encryption keys...';
        isEncryptionError = true;
      }
    }

    debugPrint('Building bubble for event: ${event.eventId} - $messageText');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isEncryptionError
                    ? Colors.orange.shade200
                    : (isMe ? Colors.blue : Colors.grey.shade300),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isMe)
                    Text(
                      sender.calcDisplayname(),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  Text(
                    messageText,
                    style: TextStyle(
                      color: isEncryptionError
                          ? Colors.black87
                          : (isMe ? Colors.white : Colors.black),
                      fontStyle: isEncryptionError
                          ? FontStyle.italic
                          : FontStyle.normal,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatTime(event.originServerTs),
                    style: TextStyle(
                      fontSize: 10,
                      color: isMe ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEncryptionWarning() {
    return Container(
      color: Colors.orange.shade100,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Icons.warning, color: Colors.orange),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Verification needed',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'Verify this session to decrypt messages',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () {
              // Navigate to verification screen
              _showVerificationDialog();
            },
            child: const Text('Verify'),
          ),
        ],
      ),
    );
  }

  void _showVerificationDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Session Verification'),
        content: const Text(
          'To decrypt messages in this room, you need to verify this session with your recovery key or another verified device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              // Navigate to your verification page
              _promptRecoveryKey();
            },
            child: const Text('Verify Now'),
          ),
        ],
      ),
    );
  }

  void _promptRecoveryKey() {
    final recoveryKeyController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enter Recovery Key'),
        content: TextField(
          controller: recoveryKeyController,
          decoration: const InputDecoration(
            hintText: 'Recovery key',
            border: OutlineInputBorder(),
          ),
          obscureText: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await _verifyWithRecoveryKey(recoveryKeyController.text.trim());
            },
            child: const Text('Verify'),
          ),
        ],
      ),
    );
  }

  Future<void> _verifyWithRecoveryKey(String recoveryKey) async {
    if (recoveryKey.isEmpty) return;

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
                  Text('Verifying...'),
                ],
              ),
            ),
          ),
        ),
      );

      final encryption = widget.room.client.encryption;
      if (encryption == null) {
        throw Exception('Encryption not available');
      }

      // Bootstrap and verify
      await encryption.bootstrap(
        onUpdate: (bootstrap) async {
          debugPrint('Bootstrap state: ${bootstrap.state}');

          if (bootstrap.state == 'ask-ssss-key' ||
              bootstrap.state == 'askSSSSKey') {
            try {
              await bootstrap.openExistingSsss();
            } catch (e) {
              debugPrint('Error opening SSSS: $e');
            }
          }
        },
      );

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Session verified successfully!'),
            backgroundColor: Colors.green,
          ),
        );

        setState(() {
          _showEncryptionWarning = false;
        });

        // Reload timeline to decrypt messages
        _loadTimeline();
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Verification failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.room.getLocalizedDisplayname()),
            Text(
              '${widget.room.summary.mJoinedMemberCount ?? 0} members',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_showEncryptionWarning) _buildEncryptionWarning(),
          if (_isLoadingMore)
            const Padding(
              padding: EdgeInsets.all(8),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _timeline == null || _timeline!.events.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.chat_bubble_outline,
                          size: 64,
                          color: Colors.grey,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No messages yet',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                        const SizedBox(height: 8),
                        if (widget.room.encrypted)
                          Text(
                            'This is an encrypted room',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade500,
                            ),
                          ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    reverse: true,
                    itemCount: _timeline!.events.length,
                    itemBuilder: (context, index) {
                      final event = _timeline!.events[index];

                      // Show both regular messages and encrypted messages
                      if (event.type != EventTypes.Message &&
                          event.type != EventTypes.Encrypted) {
                        return const SizedBox.shrink();
                      }

                      return _buildBubble(event);
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: 'Message…',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _sendMessage,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _timeline?.cancelSubscriptions();
    super.dispose();
  }
}
