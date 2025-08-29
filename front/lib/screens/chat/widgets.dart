import 'package:audioplayers/audioplayers.dart';
import 'package:chat_app_flutter/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'dart:io';
import 'package:gallery_saver/gallery_saver.dart';
import '../../models/message.dart' as models;
import 'package:path/path.dart' as path; // add this for basename extraction
import 'dart:html' as html;

Widget chatInputField({
  required TextEditingController controller,
  required FocusNode focusNode,
  required VoidCallback onSend,
  required bool showEmojiPicker,
  required VoidCallback onEmojiToggle,
  required List<PlatformFile> selectedFiles,
  required void Function(int) onRemoveFile,
  required Future<List<PlatformFile>?> Function() pickFiles,
}) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (selectedFiles.isNotEmpty)
        SizedBox(
          height: 70,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: selectedFiles.length,
            itemBuilder: (context, index) {
              final file = selectedFiles[index];
              return Stack(
                children: [
                  Container(
                    margin: const EdgeInsets.all(8),
                    width: 60,
                    height: 60,
                    color: Colors.grey[300],
                    child: Center(child: Text(file.name)),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: GestureDetector(
                      onTap: () => onRemoveFile(index),
                      child: const CircleAvatar(
                        radius: 10,
                        backgroundColor: Colors.red,
                        child: Icon(Icons.close, size: 12, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      Row(
        children: [
          IconButton(
            icon: const Icon(Icons.emoji_emotions_outlined),
            onPressed: onEmojiToggle,
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Type a message',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => onSend(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.attach_file),
            onPressed: () async {
              final files = await pickFiles();
              if (files != null && files.isNotEmpty) {
                // User's onAddFiles callback in main widget
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.send),
            onPressed: onSend,
          ),
        ],
      ),
      if (showEmojiPicker)
        SizedBox(
          height: 250,
          child: EmojiPicker(
            onEmojiSelected: (category, emoji) {
              controller.text += emoji.emoji;
              controller.selection = TextSelection.fromPosition(
                  TextPosition(offset: controller.text.length));
            },
          ),
        ),
    ],
  );
}

Widget buildPopupMenu(
  models.Message msg, {
  required Offset position,
  required void Function(models.Message) onCopy,
  required void Function(models.Message) onEdit,
  required VoidCallback onDismiss,
}) {
  return Positioned(
    left: position.dx,
    top: position.dy,
    child: Material(
      elevation: 4,
      child: Container(
        color: Colors.white,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.copy),
              onPressed: () => onCopy(msg),
            ),
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => onEdit(msg),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    ),
  );
}

Widget buildMessageContent(
  models.Message msg,
  String? editingMessageId,
  TextEditingController editController, {
  required VoidCallback onEditCancel,
  required Future<void> Function(String) onEditSave,
  models.Message? Function(String)? getMessageById,
}) {
  final isEditing = editingMessageId == msg.id;
  
  // Build reply preview if this message is a reply
  Widget? replyPreview;
  if (msg.replyTo != null && getMessageById != null) {
    final repliedMessage = getMessageById(msg.replyTo!);
    if (repliedMessage != null) {
      final previewText = repliedMessage.content.isNotEmpty 
          ? repliedMessage.content 
          : repliedMessage.fileUrl != null 
              ? 'File' 
              : 'Message';
              
      replyPreview = Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8.0),
        margin: const EdgeInsets.only(bottom: 4.0),
        decoration: BoxDecoration(
          color: Colors.grey[200],
          borderRadius: BorderRadius.circular(8.0),
          border: Border(
            left: BorderSide(
              color: Colors.blue,
              width: 3.0,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Replying to ${repliedMessage.sender.split('@')[0]}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12.0,
                color: Colors.blue,
              ),
            ),
            const SizedBox(height: 4.0),
            Text(
              previewText.length > 50 
                  ? '${previewText.substring(0, 50)}...' 
                  : previewText,
              style: const TextStyle(fontSize: 14.0),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    }
  }

  if (isEditing) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (replyPreview != null) replyPreview,
        TextField(
          controller: editController,
          maxLines: null,
          autofocus: true,
          decoration: InputDecoration(
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.cancel),
                  onPressed: onEditCancel,
                ),
                IconButton(
                  icon: const Icon(Icons.save),
                  onPressed: () async {
                    final text = editController.text.trim();
                    if (text.isNotEmpty) {
                      await onEditSave(text);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  } else {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (replyPreview != null) replyPreview,
        if (msg.fileUrl != null && msg.fileUrl!.isNotEmpty)
          _buildFilePreview(msg.fileUrl!),
        Text(msg.content),
      ],
    );
  }
}
Widget _buildFilePreview(String fileUrl) {
  final isImage = fileUrl.endsWith('.jpg') ||
      fileUrl.endsWith('.jpeg') ||
      fileUrl.endsWith('.png') ||
      fileUrl.endsWith('.gif') ||
      fileUrl.endsWith('.webp');
  final fileName = path.basename(Uri.parse(fileUrl).path);

  final isVideo = fileUrl.endsWith('.mp4') || fileUrl.endsWith('.webm');
  final isAudio = fileUrl.endsWith('.mp3') || fileUrl.endsWith('.wav');

  if (isVideo) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InlineVideoPlayer(url: fileUrl),
        Row(
          children: [
            TextButton.icon(
              icon: const Icon(Icons.download),
              label: const Text("Download"),
              onPressed: () => _downloadFile(fileUrl),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              icon: const Icon(Icons.save_alt),
              label: const Text("Save"),
              onPressed: () => _saveFileToGalleryOrDevice(fileUrl, fileName),
            ),
          ],
        ),
      ],
    );
  } else if (isAudio) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InlineAudioPlayer(url: fileUrl),
        Row(
          children: [
            TextButton.icon(
              icon: const Icon(Icons.download),
              label: const Text("Download"),
              onPressed: () => _downloadFile(fileUrl),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              icon: const Icon(Icons.save_alt),
              label: const Text("Save"),
              onPressed: () => _saveFileToGalleryOrDevice(fileUrl, fileName),
            ),
          ],
        ),
      ],
    );
  } else if (isImage) {
    return GestureDetector(
      onTap: () {
        showDialog(
          context: navigatorKey.currentContext!, // Make sure navigatorKey is defined
          builder: (_) => Dialog(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.network(fileUrl),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.download),
                      label: const Text("Download"),
                      onPressed: () => _downloadFile(fileUrl),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      icon: const Icon(Icons.save_alt),
                      label: const Text("Save"),
                      onPressed: () => _saveFileToGalleryOrDevice(fileUrl, fileName),
                    ),
                  ],
                )
              ],
            ),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            fileUrl,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return const Center(child: CircularProgressIndicator());
            },
            errorBuilder: (context, error, stackTrace) =>
                const Text('❌ Failed to load image'),
          ),
        ),
      ),
    );
  } else {
    // Other file types
    return Row(
      children: [
        const Icon(Icons.attach_file),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            fileName,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton.icon(
          icon: const Icon(Icons.download),
          label: const Text("Download"),
          onPressed: () => _downloadFile(fileUrl),
        ),
        const SizedBox(width: 8),
        TextButton.icon(
          icon: const Icon(Icons.save_alt),
          label: const Text("Save"),
          onPressed: () => _saveFileToGalleryOrDevice(fileUrl, fileName),
        ),
      ],
    );
  }
}

// Example placeholder functions for saving file to gallery or device.
// You should implement these to fit your app's logic and platform support.

Future<void> _saveFileToGalleryOrDevice(String url, String fileName) async {
  if (kIsWeb) {
    // Web: trigger browser download
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', fileName)
      ..click();
  } else {
    // Mobile / Android: save file using Dio + GallerySaver or open file
    try {
      final dir = await getApplicationDocumentsDirectory();
      final savePath = '${dir.path}/$fileName';

      final response = await Dio().download(url, savePath);

      if (response.statusCode == 200) {
        final isImage = fileName.endsWith('.jpg') || fileName.endsWith('.png') || fileName.endsWith('.jpeg');
        final isVideo = fileName.endsWith('.mp4') || fileName.endsWith('.mov');
        if (isImage) {
          await GallerySaver.saveImage(savePath);
          debugPrint('✅ Image saved to gallery: $fileName');
        } else if (isVideo) {
          await GallerySaver.saveVideo(savePath);
          debugPrint('✅ Video saved to gallery: $fileName');
        } else {
          await OpenFilex.open(savePath);
          debugPrint('✅ File opened: $fileName');
        }
      } else {
        debugPrint('❌ Failed to download file.');
      }
    } catch (e) {
      debugPrint('❌ Download error: $e');
    }
  }
}


Future<void> _downloadFile(String url) async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final fileName = url.split('/').last;
    final savePath = '${dir.path}/$fileName';

    final response = await Dio().download(url, savePath);

    if (response.statusCode == 200) {
      final isImage = fileName.endsWith('.jpg') || fileName.endsWith('.png');
      if (isImage) {
        await GallerySaver.saveImage(savePath);
        debugPrint('✅ Image saved to gallery: $fileName');
      } else {
        await OpenFilex.open(savePath);
        debugPrint('✅ File opened: $fileName');
      }

      // Optional snackbar (requires BuildContext passed)
      // ScaffoldMessenger.of(context).showSnackBar(
      //   SnackBar(content: Text('Downloaded: $fileName')),
      // );
    } else {
      debugPrint('❌ Failed to download file.');
    }
  } catch (e) {
    debugPrint('❌ Download error: $e');
  }
}

class InlineVideoPlayer extends StatefulWidget {
  final String url;
  const InlineVideoPlayer({super.key, required this.url});

  @override
  State<InlineVideoPlayer> createState() => _InlineVideoPlayerState();
}

class _InlineVideoPlayerState extends State<InlineVideoPlayer> {
  late VideoPlayerController _videoController;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _videoController = VideoPlayerController.network(widget.url)
      ..initialize().then((_) {
        setState(() {
          _initialized = true;
        });
      });
  }

  @override
  void dispose() {
    _videoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const SizedBox(
        height: 100,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return AspectRatio(
      aspectRatio: _videoController.value.aspectRatio,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          VideoPlayer(_videoController),
          VideoProgressIndicator(_videoController, allowScrubbing: true),
          Positioned(
            bottom: 8,
            right: 8,
            child: IconButton(
              icon: Icon(
                _videoController.value.isPlaying
                    ? Icons.pause_circle
                    : Icons.play_circle,
                size: 30,
                color: Colors.white,
              ),
              onPressed: () {
                setState(() {
                  if (_videoController.value.isPlaying) {
                    _videoController.pause();
                  } else {
                    _videoController.play();
                  }
                });
              },
            ),
          ),
        ],
      ),
    );
  }
}

class InlineAudioPlayer extends StatefulWidget {
  final String url;
  const InlineAudioPlayer({super.key, required this.url});

  @override
  State<InlineAudioPlayer> createState() => _InlineAudioPlayerState();
}

class _InlineAudioPlayerState extends State<InlineAudioPlayer> {
  final ap.AudioPlayer _audioPlayer = ap.AudioPlayer();
  bool _isPlaying = false;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();

    _audioPlayer.onPlayerStateChanged.listen((state) {
         if (!mounted) return;
      setState(() {
        _isPlaying = state == ap.PlayerState.playing;
      });
    });

    _audioPlayer.onDurationChanged.listen((d) {
        if (!mounted) return;
      setState(() {
        _duration = d;
      });
    });

    _audioPlayer.onPositionChanged.listen((p) {
         if (!mounted) return;
      setState(() {
        _position = p;
      });
    });
  _initAudio();
  }
Future<void> _initAudio() async {
  try {
    await _audioPlayer
        .setSourceUrl(widget.url)
        .timeout(const Duration(seconds: 10));
  } catch (e) {
    print('❌ Failed to load audio from ${widget.url}: $e');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Audio failed to load')),
      );
    }
  }  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Slider(
          min: 0,
          max: _duration.inMilliseconds.toDouble(),
          value: _position.inMilliseconds.clamp(0, _duration.inMilliseconds).toDouble(),
          onChanged: (value) {
            _audioPlayer.seek(Duration(milliseconds: value.toInt()));
          },
        ),
        Row(
          children: [
            IconButton(
              icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: () {
                if (_isPlaying) {
                  _audioPlayer.pause();
                } else {
                  _audioPlayer.resume();
                }
              },
            ),
            Text('${_position.inSeconds}/${_duration.inSeconds} sec'),
          ],
        ),
      ],
    );
  }
}



/// A chat bubble for group messages, with sender, time, edit, delete, selection, etc.
class GroupMessageBubble extends StatelessWidget {
  final models.Message message;
  final bool isSender;
  final bool isSelected;
  final String? editingMessageId;
  final TextEditingController? editController;
  final VoidCallback? onTap;
  final void Function(LongPressStartDetails)? onLongPress;
  final Future<void> Function(String)? onEdit;
  final VoidCallback? onDelete;
  final String Function(String)? usernameResolver;
  final models.Message? Function(String)? getMessageById;

  const GroupMessageBubble({
    super.key,
    required this.message,
    required this.isSender,
    this.isSelected = false,
    this.editingMessageId,
    this.editController,
    this.onTap,
    this.onLongPress,
    this.onEdit,
    this.onDelete,
    this.usernameResolver,
    this.getMessageById,
  });

  @override
  Widget build(BuildContext context) {
    final isEditing = editingMessageId == message.id;
    final bubbleColor = isSender
        ? (isSelected ? Colors.blue[400] : Colors.blue[200])
        : (isSelected ? Colors.grey[400] : Colors.grey[300]);
    final align = isSender ? Alignment.centerRight : Alignment.centerLeft;
    final borderRadius = BorderRadius.only(
      topLeft: const Radius.circular(16),
      topRight: const Radius.circular(16),
      bottomLeft: Radius.circular(isSender ? 16 : 0),
      bottomRight: Radius.circular(isSender ? 0 : 16),
    );

    return Align(
      alignment: align,
      child: GestureDetector(
        onTap: onTap,
        onLongPressStart: onLongPress,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.7,
          ),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: borderRadius,
            border: isSelected
                ? Border.all(color: Colors.blueAccent, width: 2)
                : null,
          ),
          child: buildMessageContent(
            message,
            isEditing ? message.id : null,
            editController ?? TextEditingController(text: message.content),
            onEditCancel: () {
              if (onEdit != null) {
                onEdit!(message.id);
              }
            },
            onEditSave: (newText) async {
              if (onEdit != null) {
                await onEdit!(newText);
              }
            },
            getMessageById: getMessageById,
          ),
        ),
      ),
    );
  }
}

String _formatTime(String iso) {
  try {
    final dt = DateTime.parse(iso).toLocal();
    return "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
  } catch (_) {
    return '';
  }
}

Widget GroupChatInputField({
  required TextEditingController controller,
  required FocusNode focusNode,
  required VoidCallback onSend,
  required bool showEmojiPicker,
  required VoidCallback onEmojiToggle,
  required List<PlatformFile> selectedFiles,
  required void Function(int) onRemoveFile,
  required Future<List<PlatformFile>?> Function() pickFiles,
}) =>
    chatInputField(
      controller: controller,
      focusNode: focusNode,
      onSend: onSend,
      showEmojiPicker: showEmojiPicker,
      onEmojiToggle: onEmojiToggle,
      selectedFiles: selectedFiles,
      onRemoveFile: onRemoveFile,
      pickFiles: pickFiles,
    );
