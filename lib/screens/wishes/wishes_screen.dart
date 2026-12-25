// screens/wishes/wishes_screen.dart
//
// Birthday Wishes / Marriage Day Wishes (from the Headlines tab).
// Readers send a poster: photo + name + designation of the person being wished + greeting +
// photo + name + designation of the person sending them (at the bottom of the poster).
// Posters appear here once an editor approves them.

import 'package:news_app/utils/app_colors.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/api_client.dart';
import '../../services/app_strings.dart';
import '../../services/community_service.dart';
import '../../services/submission_service.dart';
import '../home/onboarding/welcome_screen.dart';
import '../../widgets/common/text_limit.dart';

List<Color> _wishColors(String kind) =>
    kind == 'birthday' ? const [AppColors.greenMid, AppColors.green] : const [AppColors.green, AppColors.greenDeep];

String _wishTitle(String kind) => kind == 'birthday' ? 'Happy Birthday' : 'Happy Wedding Anniversary';
String _wishTitleTe(String kind) => kind == 'birthday' ? 'పుట్టినరోజు శుభాకాంక్షలు' : 'పెళ్లిరోజు శుభాకాంక్షలు';

class WishesScreen extends StatefulWidget {
  final String kind; // birthday | anniversary
  final String language;

  const WishesScreen({super.key, required this.kind, required this.language});

  @override
  State<WishesScreen> createState() => _WishesScreenState();
}

class _WishesScreenState extends State<WishesScreen> {
  List<Wish> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final w = await CommunityService.instance.wishes(kind: widget.kind);
      if (mounted) {
        setState(() {
        _items = w;
        _loading = false;
      });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    if (Supabase.instance.client.auth.currentSession == null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sign in to send wishes'),
          content: const Text('Please sign in or create a free account to send a wishes poster.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign in')),
          ],
        ),
      );
      if (go == true && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const WelcomeScreen()));
      return;
    }
    final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => WishFormScreen(kind: widget.kind)));
    if (sent == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _wishColors(widget.kind);
    final title = AppStrings.t(widget.kind == 'birthday' ? 'birthday_wishes' : 'anniversary_wishes', widget.language);
    return Scaffold(
      backgroundColor: const Color(0xFFFFF7FB),
      appBar: AppBar(
        flexibleSpace: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: colors))),
        foregroundColor: Colors.white,
        title: Text(title, style: GoogleFonts.notoSansTelugu(fontWeight: FontWeight.w800, fontSize: 18)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: colors.first,
        foregroundColor: Colors.white,
        onPressed: _send,
        icon: Icon(widget.kind == 'birthday' ? Icons.cake_rounded : Icons.favorite_rounded),
        label: const Text('Send wishes'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 120),
                      Icon(widget.kind == 'birthday' ? Icons.cake_outlined : Icons.favorite_border_rounded, size: 64, color: colors.first.withValues(alpha: 0.5)),
                      const SizedBox(height: 12),
                      Center(child: Text('No wishes yet — send the first one!', style: GoogleFonts.inter(color: Colors.black54))),
                    ])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 18),
                      itemBuilder: (_, i) {
                        final w = _items[i];
                        return SharableWishPoster(wish: w);
                      },
                    ),
            ),
    );
  }
}

/// The poster: header banner, photo, name, greeting, and "Wishes from" strip at the bottom.
class WishPoster extends StatelessWidget {
  final String kind;
  final ImageProvider? photo;
  final String recipientName;
  final String message;
  final String fromNames;
  final String details; // designation / about the person, up to 2 lines under the name

  final ImageProvider? spousePhoto; // only older anniversary posters have this second photo
  final ImageProvider? fromPhoto; // the person sending the wishes
  final String fromDetails; // the sender's designation
  final bool showEmptyPhotos; // form preview: show where the sender's photo will go

  const WishPoster({
    super.key,
    required this.kind,
    this.photo,
    this.spousePhoto,
    required this.recipientName,
    required this.message,
    required this.fromNames,
    this.details = '',
    this.fromPhoto,
    this.fromDetails = '',
    this.showEmptyPhotos = false,
  });

  Widget _photoFrame(ImageProvider? image, double ratio, IconData empty, {bool round = false}) => AspectRatio(
        aspectRatio: ratio,
        child: Container(
          decoration: BoxDecoration(
            shape: round ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: round ? null : BorderRadius.circular(22),
            border: Border.all(color: Colors.white, width: 5),
            color: Colors.white24,
            image: image == null ? null : DecorationImage(image: image, fit: BoxFit.cover),
          ),
          child: image == null ? Icon(empty, color: Colors.white70, size: 72) : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = _wishColors(kind);
    final couple = kind == 'anniversary';
    final twoPhotos = couple && spousePhoto != null;
    // A little taller when the sender's photo is shown, so the main photo stays the biggest.
    final ratio = fromPhoto != null || showEmptyPhotos ? 7 / 9 : 4 / 5;
    // Drawn at one size and scaled to fit, so both photos keep the same
    // proportions on every phone and in the small form preview.
    const drawWidth = 380.0;
    // Long names and greetings make the poster taller, so no words are cut off.
    final dir = Directionality.of(context);
    double extra(String text, TextStyle style, double width, int lines) {
      double height(int? maxLines) {
        final p = TextPainter(text: TextSpan(text: text.trim(), style: style), textDirection: dir, maxLines: maxLines)..layout(maxWidth: width);
        final h = p.height;
        p.dispose();
        return h;
      }

      return height(null) - height(lines);
    }

    final nameStyle = GoogleFonts.notoSansTelugu(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, height: 1.2);
    final detailStyle = GoogleFonts.notoSansTelugu(color: Colors.white.withValues(alpha: 0.92), fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3);
    final messageStyle = GoogleFonts.notoSansTelugu(color: Colors.white, fontSize: 14, height: 1.4);
    final fromStyle = GoogleFonts.notoSansTelugu(fontSize: 13.5, fontWeight: FontWeight.w800, height: 1.25, color: const Color(0xFF212121));
    final fromDetailStyle = GoogleFonts.notoSansTelugu(fontSize: 11, fontWeight: FontWeight.w600, height: 1.25, color: Colors.black54);
    final fromWidth = fromPhoto != null || showEmptyPhotos ? 184.0 : 304.0;
    final drawHeight = drawWidth / ratio +
        extra(recipientName, nameStyle, drawWidth - 32, 2) +
        extra(details, detailStyle, drawWidth - 40, 2) +
        extra(message, messageStyle, drawWidth - 44, 3) +
        extra(fromNames, fromStyle, fromWidth, 2) +
        extra(fromDetails, fromDetailStyle, fromWidth, 2);
    return MediaQuery.withNoTextScaling(
      child: AspectRatio(
      aspectRatio: drawWidth / drawHeight,
      child: FittedBox(
        child: Container(
        width: drawWidth,
        height: drawHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          boxShadow: [BoxShadow(color: colors.last.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            const SizedBox(height: 14),
            Text(_wishTitleTe(kind), style: GoogleFonts.notoSansTelugu(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            Text(_wishTitle(kind).toUpperCase(), style: GoogleFonts.inter(color: Colors.white70, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Expanded(
              // Anniversary: one wide photo of the couple together.
              // Posters already sent with two photos still show both, side by side.
              child: twoPhotos
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 1.91, // both frames and the gap; never wider than the poster
                          child: Row(
                            children: [
                              Expanded(child: _photoFrame(photo, 0.92, Icons.man_rounded)),
                              const SizedBox(width: 12),
                              Expanded(child: _photoFrame(spousePhoto, 0.92, Icons.woman_rounded)),
                            ],
                          ),
                        ),
                      ),
                    )
                  : _photoFrame(photo, couple ? 1.7 : 1, couple ? Icons.people_alt_rounded : Icons.person_rounded, round: !couple),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                recipientName.isEmpty ? 'Name' : recipientName,
                textAlign: TextAlign.center,
                style: nameStyle,
              ),
            ),
            // Two lines under the name: designation and a little about the person
            if (details.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                child: Text(
                  details.trim(),
                  textAlign: TextAlign.center,
                  style: detailStyle,
                ),
              ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Text(
                message.isEmpty ? 'Your greeting message' : message,
                textAlign: TextAlign.center,
                style: messageStyle,
              ),
            ),
            const SizedBox(height: 12),
            // "Wishes from" strip: the sender's photo, name and designation, and the M2M logo
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  if (fromPhoto != null || showEmptyPhotos) ...[
                    Container(
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.first, width: 2.5),
                        color: AppColors.greenTint,
                        image: fromPhoto == null ? null : DecorationImage(image: fromPhoto!, fit: BoxFit.cover),
                      ),
                      child: fromPhoto == null ? Icon(Icons.person_rounded, color: colors.first, size: 58) : null,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('శుభాకాంక్షలతో • WISHES FROM', style: GoogleFonts.notoSansTelugu(fontSize: 10, fontWeight: FontWeight.w800, color: colors.last, letterSpacing: 0.8)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          fromNames.isEmpty ? 'Name of the sender' : fromNames,
                          textAlign: TextAlign.center,
                          style: fromStyle,
                        ),
                        if (fromDetails.trim().isNotEmpty)
                          Text(
                            fromDetails.trim(),
                            textAlign: TextAlign.center,
                            style: fromDetailStyle,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Client's M2M brand logo on every poster
                  Image.asset('assets/public/images/brand/m2m_logo.png', width: 44, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
      ),
    );
  }
}

/// A published poster with a WhatsApp logo button underneath (shares the poster picture).
class SharableWishPoster extends StatefulWidget {
  final Wish wish;
  const SharableWishPoster({super.key, required this.wish});

  @override
  State<SharableWishPoster> createState() => _SharableWishPosterState();
}

class _SharableWishPosterState extends State<SharableWishPoster> {
  final _posterKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    setState(() => _sharing = true);
    final w = widget.wish;
    final text = '${_wishTitleTe(w.kind)}\n${w.recipientName}\n\n— Minute 2 Minute (M2M)';
    try {
      final boundary = _posterKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(png!.buffer.asUint8List(), mimeType: 'image/png', name: 'wishes.png')],
        text: text,
      ));
    } catch (_) {
      await SharePlus.instance.share(ShareParams(text: text));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.wish;
    final colors = _wishColors(w.kind);
    return Column(
      children: [
        RepaintBoundary(
          key: _posterKey,
          child: WishPoster(
            kind: w.kind,
            photo: w.photoUrl == null ? null : CachedNetworkImageProvider(w.photoUrl!),
            spousePhoto: w.spousePhotoUrl == null ? null : CachedNetworkImageProvider(w.spousePhotoUrl!),
            recipientName: w.recipientName,
            message: w.message,
            fromNames: w.fromNames,
            details: w.details,
            fromPhoto: w.fromPhotoUrl == null ? null : CachedNetworkImageProvider(w.fromPhotoUrl!),
            fromDetails: w.fromDetails,
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          // Client: just the WhatsApp logo, no word on the button.
          child: Material(
            color: const Color(0xFF25D366),
            shape: const CircleBorder(),
            elevation: 2,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _sharing ? null : _share,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: _sharing
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const FaIcon(FontAwesomeIcons.whatsapp, size: 26, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
        Container(height: 2, margin: const EdgeInsets.only(top: 6), color: colors.first.withValues(alpha: 0.08)),
      ],
    );
  }
}

enum _PhotoOf { receiver, sender }

class WishFormScreen extends StatefulWidget {
  final String kind;
  const WishFormScreen({super.key, required this.kind});

  @override
  State<WishFormScreen> createState() => _WishFormScreenState();
}

class _WishFormScreenState extends State<WishFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _message = TextEditingController();
  final _from = TextEditingController();
  final _details = TextEditingController();
  final _fromDetails = TextEditingController();
  XFile? _photo, _fromPhoto;
  Uint8List? _bytes, _fromBytes;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _message.text = widget.kind == 'birthday' ? 'మీకు పుట్టినరోజు శుభాకాంక్షలు! 🎂' : 'మీకు పెళ్లిరోజు శుభాకాంక్షలు! 💐';
    for (final c in [_name, _message, _from, _details, _fromDetails]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _message, _from, _details, _fromDetails]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(_PhotoOf who) async {
    final p = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (p == null) return;
    final b = await p.readAsBytes();
    if (b.length > 10 * 1024 * 1024) {
      _snack('Photo must be 10 MB or smaller.');
      return;
    }
    setState(() {
      switch (who) {
        case _PhotoOf.receiver:
          _photo = p;
          _bytes = b;
        case _PhotoOf.sender:
          _fromPhoto = p;
          _fromBytes = b;
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      String? mediaId;
      if (_bytes != null) mediaId = await SubmissionService().uploadImage(_bytes!, fileName: _photo!.name);
      String? fromMediaId;
      if (_fromBytes != null) fromMediaId = await SubmissionService().uploadImage(_fromBytes!, fileName: _fromPhoto!.name);
      final w = await CommunityService.instance.sendWish(
        kind: widget.kind,
        photoMediaId: mediaId,
        recipientName: _name.text.trim(),
        message: _message.text.trim(),
        fromNames: _from.text.trim(),
        details: _details.text.trim(),
        fromPhotoMediaId: fromMediaId,
        fromDetails: _fromDetails.text.trim(),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.check_circle_rounded, color: AppColors.green, size: 40),
          title: Text(w.status == 'approved' ? 'Wishes published' : 'Wishes sent'),
          content: Text(w.status == 'approved' ? 'Your poster is now visible to everyone.' : 'Your poster will appear after our team reviews it.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not send your wishes. Please try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.green)),
      );

  Widget _photoButton(Uint8List? photo, VoidCallback onPressed, {String upload = 'Upload photo', String change = 'Change photo'}) => OutlinedButton.icon(
        onPressed: onPressed,
        icon: photo == null ? const Icon(Icons.add_a_photo_rounded) : CircleAvatar(radius: 14, backgroundImage: MemoryImage(photo)),
        label: Text(photo == null ? upload : change),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      );

  InputDecoration _dec(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  @override
  Widget build(BuildContext context) {
    final colors = _wishColors(widget.kind);
    final couple = widget.kind == 'anniversary';
    return Scaffold(
      backgroundColor: const Color(0xFFFFF7FB),
      appBar: AppBar(
        flexibleSpace: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: colors))),
        foregroundColor: Colors.white,
        title: Text(widget.kind == 'birthday' ? 'Birthday Wishes' : 'Marriage Day Wishes'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Preview', style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: Colors.black54)),
            const SizedBox(height: 8),
            Center(
              child: SizedBox(
                width: 300,
                child: WishPoster(
                  kind: widget.kind,
                  photo: _bytes == null ? null : MemoryImage(_bytes!),
                  recipientName: _name.text,
                  message: _message.text,
                  fromNames: _from.text,
                  details: _details.text,
                  fromPhoto: _fromBytes == null ? null : MemoryImage(_fromBytes!),
                  fromDetails: _fromDetails.text,
                  showEmptyPhotos: true,
                ),
              ),
            ),
            const SizedBox(height: 18),
            _heading(couple ? 'Couple receiving the wishes' : 'Person receiving the wishes'),
            _photoButton(
              _bytes,
              () => _pick(_PhotoOf.receiver),
              upload: couple ? 'Upload photo of the couple together' : 'Upload photo',
              change: couple ? 'Change photo of the couple' : 'Change photo',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              inputFormatters: const [TextLimit(120)],
              decoration: _dec(couple ? 'Names of husband and wife' : 'Name', couple ? Icons.people_alt_rounded : Icons.person_rounded).copyWith(counter: LimitCounter(_name, 120)),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Please enter the name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _details,
              inputFormatters: const [TextLimit(160)],
              minLines: 2,
              maxLines: 2,
              decoration: _dec('Designation / about them (optional)', Icons.badge_rounded).copyWith(counter: LimitCounter(_details, 160)),
            ),
            const SizedBox(height: 4),
            TextFormField(
              controller: _message,
              inputFormatters: const [TextLimit(500)],
              maxLines: 3,
              decoration: _dec('Greeting message', Icons.edit_note_rounded).copyWith(counter: LimitCounter(_message, 500)),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Please enter a message' : null,
            ),
            const SizedBox(height: 10),
            _heading('Person sending the wishes'),
            _photoButton(_fromBytes, () => _pick(_PhotoOf.sender)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _from,
              inputFormatters: const [TextLimit(300)],
              decoration: _dec('Name', Icons.person_rounded).copyWith(counter: LimitCounter(_from, 300)),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Please enter who is sending the wishes' : null,
            ),
            const SizedBox(height: 4),
            TextFormField(
              controller: _fromDetails,
              inputFormatters: const [TextLimit(160)],
              minLines: 2,
              maxLines: 2,
              decoration: _dec('Designation (optional)', Icons.badge_rounded).copyWith(counter: LimitCounter(_fromDetails, 160)),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _sending ? null : _submit,
              style: FilledButton.styleFrom(backgroundColor: colors.first, minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: _sending ? const CircularProgressIndicator(color: Colors.white) : const Text('Send wishes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}
