import 'package:news_app/utils/app_colors.dart';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
// screens/contributor/news_submission_form.dart


import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, TextInputFormatter;
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/location_data.dart';
import '../../services/location_repository.dart';
import '../../services/category_repository.dart';
import '../../models/news_submission.dart';
import '../../services/api_client.dart' show ApiException;
import '../../services/submission_service.dart';
import '../../services/video_prep.dart';
import '../../widgets/common/app_media_viewer.dart';
import '../../widgets/common/full_story_word_limit.dart';
import '../../models/news_article.dart' show kAuthorDesignations;
import '../../widgets/news/news_brand.dart';
import 'my_submissions_screen.dart';
import 'video_edit_screen.dart';
import '../../widgets/common/text_limit.dart';

// ============================================================
// CONFIGURATION
// ============================================================

// Categories come from the API (/v1/categories); the fixed list is only a fallback if it's unreachable.
const List<String> _fallbackCategories = [
  'Politics',
  'Movies',
  'Sports',
  'Business',
  'National News',
  'World News',
  'Devotional',
  'Weather',
  'Telangana Excise Department',
  'Telangana Revenue Department',
  'Telangana Police Department',
  'Real Estate',
  'Houses',
  'Lands / Plots',
  'Job Opportunities',
  'Telangana',
  'Andhra Pradesh',
];

List<String> get kNewsCategories {
  final fromApi = CategoryRepository.instance.items.map((c) => c.nameEn).toList();
  return fromApi.isNotEmpty ? fromApi : _fallbackCategories;
}

const List<String> kAllowedStates = ['Telangana', 'Andhra Pradesh'];

const List<String> kAllowedImageExtensions = ['jpg', 'jpeg', 'png', 'webp'];
const List<String> kAllowedVideoExtensions = ['mp4', 'mov', 'm4v', 'webm', '3gp'];

const int kMaxImageSizeMb = 10; // the server's limit
const int kMaxVideoSizeMb = 50;

const int kDescriptionMinLength = 20; // the server's minimum for a story

// ============================================================
// NEWS SUBMISSION FORM
// ============================================================

class NewsSubmissionForm extends StatefulWidget {
  /// Direct upload (editors and admins): the story goes live at once, without review.
  /// The server checks the role again.
  final bool directPublish;
  final SubmissionService? service; // tests

  const NewsSubmissionForm({super.key, this.directPublish = false, this.service});

  @override
  State<NewsSubmissionForm> createState() => _NewsSubmissionFormState();
}

class _NewsSubmissionFormState extends State<NewsSubmissionForm> {
  final _formKey = GlobalKey<FormState>();

  late final _submissionService = widget.service ?? SubmissionService();
  bool get _direct => widget.directPublish;

  // Direct upload: kept while the same story is tried again, so it is published only once.
  String? _requestId;
  String? _requestStory;
  // A photo or video that is already uploaded is not sent again on a second try.
  Uint8List? _uploadedBytes;
  String? _uploadedId;
  final _imagePicker = ImagePicker();

  // ----------------------------------------------------------
  // CONTROLLERS
  // ----------------------------------------------------------

  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _sourceController = TextEditingController();
  final _authorController = TextEditingController();
  String? _designation; // reporter | senior_reporter | correspondent

  // ----------------------------------------------------------
  // LOCATION STATE
  // ----------------------------------------------------------

  String? _selectedState;
  String? _selectedDistrict;
  String? _selectedCity;
  String? _selectedMandal;
  String? _selectedVillage;

  // ----------------------------------------------------------
  // FORM STATE
  // ----------------------------------------------------------

  String? _selectedCategory;

  XFile? _pickedFile; // picked photo or video (works on web and mobile)
  Uint8List? _pickedBytes;
  bool _isVideo = false;
  PreparedVideo? _video; // the trimmed, smaller copy that is uploaded (phones only)
  String? _uploadedVideoId; // kept so that Retry does not upload the same video again
  double? _uploadProgress; // 0–1 while a video is uploading
  bool _uploadFailed = false;

  String? _userRole;

  int _todaySubmissionCount = 0;

  bool _loadingUsage = true;
  bool _submitting = false;

  // ----------------------------------------------------------
  // LIFECYCLE
  // ----------------------------------------------------------

  @override
  void initState() {
    super.initState();
    LocationRepository.instance.addListener(_onLocationsChanged);

    CategoryRepository.instance.init().then((_) => _refresh(), onError: (_) {});
    LocationRepository.instance.init().ignore();
    if (_direct) {
      _loadingUsage = false;
    } else {
      _loadRoleAndUsage();
    }

    _titleController.addListener(_refresh);
    _descriptionController.addListener(_refresh);
  }

  // Mandals/villages load on demand from the API; rebuild when they arrive.
  void _onLocationsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LocationRepository.instance.removeListener(_onLocationsChanged);
    _titleController.removeListener(_refresh);
    _descriptionController.removeListener(_refresh);

    _titleController.dispose();
    _descriptionController.dispose();
    _sourceController.dispose();
    _authorController.dispose();
    _video?.discard();

    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  // ============================================================
  // ROLE + USAGE
  // ============================================================

  Future<void> _loadRoleAndUsage() async {
    try {
      final role = await _submissionService.getCurrentUserRole();

      final count = await _submissionService.getTodaySubmissionCount();

      if (!mounted) return;

      setState(() {
        _userRole = role;
        _todaySubmissionCount = count;
        _loadingUsage = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _loadingUsage = false;
      });
    }
  }

  bool get _isFreelancer => _userRole == 'freelancer';

  bool get _limitReached => _isFreelancer && _todaySubmissionCount >= 10;

  int get _remainingSubmissions => (10 - _todaySubmissionCount).clamp(0, 10);

  // ============================================================
  // LOCATION HELPERS
  // ============================================================

  List<String> get _districtOptions {
    if (_selectedState == null) {
      return const [];
    }

    return getDistrictsForState(_selectedState!);
  }

  List<String> get _cityOptions {
    if (_selectedState == null || _selectedDistrict == null) {
      return const [];
    }

    return getCitiesForDistrict(_selectedState!, _selectedDistrict!);
  }

  List<String> get _mandalOptions {
    if (_selectedState == null || _selectedDistrict == null) {
      return const [];
    }

    return getMandalsForDistrict(
      _selectedState!,
      _selectedDistrict!,
      city: _selectedCity,
    );
  }

  List<String> get _villageOptions {
    if (_selectedState == null ||
        _selectedDistrict == null ||
        _selectedMandal == null) {
      return const [];
    }

    return getVillagesForLocation(
      state: _selectedState!,
      district: _selectedDistrict!,
      city: _selectedCity,
      mandal: _selectedMandal!,
    );
  }

  // ============================================================
  // LOCATION SELECTION
  // ============================================================

  void _selectState(String? value) {
    if (value == null || value == _selectedState) {
      return;
    }

    setState(() {
      _selectedState = value;

      _selectedDistrict = null;
      _selectedCity = null;
      _selectedMandal = null;
      _selectedVillage = null;
    });
  }

  void _selectDistrict(String? value) {
    if (value == null || value == _selectedDistrict) {
      return;
    }

    setState(() {
      _selectedDistrict = value;

      _selectedCity = null;
      _selectedMandal = null;
      _selectedVillage = null;
    });
  }

  void _selectCity(String? value) {
    if (value == _selectedCity) {
      return;
    }

    setState(() {
      _selectedCity = value;

      _selectedMandal = null;
      _selectedVillage = null;
    });
  }

  void _selectMandal(String? value) {
    if (value == _selectedMandal) {
      return;
    }

    setState(() {
      _selectedMandal = value;

      _selectedVillage = null;
    });
  }

  void _selectVillage(String? value) {
    setState(() {
      _selectedVillage = value;
    });
  }

  // ============================================================
  // MEDIA (PHOTO & VIDEO)
  // ============================================================

  void _showMediaPickerModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Select Media Type',
                style: GoogleFonts.playfairDisplay(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Upload a photo or video to accompany your story',
                style: GoogleFonts.inter(fontSize: 11.5, color: Colors.black54),
              ),
              const SizedBox(height: 18),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.greenTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.photo_library_outlined, color: AppColors.green),
                ),
                title: const Text('Choose Photo from Gallery', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text('JPEG, PNG, WEBP up to ${kMaxImageSizeMb}MB', style: TextStyle(fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickPhoto(source: ImageSource.gallery);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.greenTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.camera_alt_outlined, color: AppColors.green),
                ),
                title: const Text('Take Photo with Camera', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text('Capture a live picture', style: TextStyle(fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickPhoto(source: ImageSource.camera);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF5FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.video_library_outlined, color: AppColors.green),
                ),
                title: const Text('Choose Video from Gallery', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: Text('Up to ${kMaxVideoLength.inSeconds} seconds; longer videos can be trimmed', style: const TextStyle(fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickVideo(source: ImageSource.gallery);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.errorTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.videocam_outlined, color: AppColors.error),
                ),
                title: const Text('Record Video with Camera', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text('Record live video footage', style: TextStyle(fontSize: 11)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickVideo(source: ImageSource.camera);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickPhoto({ImageSource source = ImageSource.gallery}) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2400, // the server shows 1080 at most and refuses very large photos
        maxHeight: 2400,
      );

      if (picked == null) return;

      // On web, `path` is a blob URL, so take the extension from the file name.
      final extension = picked.name.split('.').last.toLowerCase();
      if (!kAllowedImageExtensions.contains(extension)) {
        _showError('Please choose a JPG, JPEG, PNG, or WEBP image.');
        return;
      }

      final data = await picked.readAsBytes();
      final sizeInMb = data.length / (1024 * 1024);

      if (sizeInMb > kMaxImageSizeMb) {
        _showError('Image is ${sizeInMb.toStringAsFixed(1)}MB. Limit is $kMaxImageSizeMb MB.');
        return;
      }

      if (!mounted) return;
      setState(() {
        _pickedFile = picked;
        _pickedBytes = data;
        _isVideo = false;
        _setVideo(null);
      });
    } catch (_) {
      _showError('Could not select that image. Please try again.');
    }
  }

  Future<void> _pickVideo({ImageSource source = ImageSource.gallery}) async {
    try {
      final picked = await _imagePicker.pickVideo(
        source: source,
        maxDuration: kMaxVideoLength, // stops the camera; longer gallery videos are trimmed next
      );

      if (picked == null) return;

      final extension = picked.name.split('.').last.toLowerCase();
      if (!kAllowedVideoExtensions.contains(extension)) {
        _showError('Please choose an MP4, MOV, WEBM or 3GP video.');
        return;
      }

      if (!kIsWeb) {
        await _prepareVideo(picked);
        return;
      }

      final data = await picked.readAsBytes();
      final sizeInMb = data.length / (1024 * 1024);

      if (sizeInMb > kMaxVideoSizeMb) {
        _showError('Video is ${sizeInMb.toStringAsFixed(1)}MB. Limit is $kMaxVideoSizeMb MB.');
        return;
      }

      if (!mounted) return;
      setState(() {
        _pickedFile = picked;
        _pickedBytes = data;
        _isVideo = true;
      });
    } catch (_) {
      _showError('Could not select that video. Please try again.');
    }
  }

  /// Opens the trim and cover screen, which returns a smaller copy of the video.
  Future<void> _prepareVideo(XFile picked) async {
    if (await picked.length() > kMaxSourceVideoMb * 1024 * 1024) {
      _showError('This video file is too large. Please choose a shorter video.');
      return;
    }
    final info = await const VideoPrep().probe(picked.path);
    if (info.duration <= Duration.zero || info.resolution.isEmpty) {
      _showError('This video could not be read. Please choose another one.');
      return;
    }
    if (!mounted) return;
    final video = await Navigator.push<PreparedVideo>(
      context,
      MaterialPageRoute(builder: (_) => VideoEditScreen(path: picked.path, info: info)),
    );
    if (video == null) return;
    if (!mounted || video.sizeBytes > kMaxVideoSizeMb * 1024 * 1024) {
      await video.discard();
      _showError('This video is still too large. Please choose a shorter part.');
      return;
    }
    setState(() {
      _pickedFile = picked;
      _pickedBytes = null;
      _isVideo = true;
      _setVideo(video);
    });
  }

  /// Replaces the prepared video and forgets the upload of the old one. Call inside setState.
  void _setVideo(PreparedVideo? video) {
    _video?.discard();
    _video = video;
    _uploadedVideoId = null;
    _uploadProgress = null;
    _uploadFailed = false;
  }

  void _removeMedia() {
    setState(() {
      _pickedFile = null;
      _pickedBytes = null;
      _isVideo = false;
      _setVideo(null);
    });
  }

  // ============================================================
  // FRIENDLY ERROR HANDLING
  // ============================================================

  void _showFriendlyError(Object error) {
    // The server's own words say best what to change (too long, wrong photo, daily limit…).
    if (error is ApiException) {
      _showError(switch (error.status) {
        401 => 'Your sign-in has expired. Please sign in again.',
        403 => _direct ? 'Only editors and admins can publish directly.' : 'You do not have permission to complete this action.',
        >= 500 => 'The server has a problem right now. Your story is still here. Please try again in a minute.',
        _ => error.message,
      });
      return;
    }

    final message = error.toString().toLowerCase();

    if (message.contains('storage') ||
        message.contains('upload') ||
        message.contains('bucket')) {
      _showError('We could not upload your photo or video. Please try again.');
      return;
    }

    if (message.contains('permission') ||
        message.contains('row level security') ||
        message.contains('forbidden') ||
        message.contains('unauthorized')) {
      _showError('You do not have permission to complete this action.');
      return;
    }

    if (message.contains('network') ||
        message.contains('socket') ||
        message.contains('connection') ||
        message.contains('timeout')) {
      _showError('Please check your internet connection and try again.');
      return;
    }

    _showError('Something went wrong. Please try again.');
  }

  // ============================================================
  // SUBMIT
  // ============================================================

  Future<void> _handleSubmit() async {
    FocusScope.of(context).unfocus();

    if (_submitting) {
      return;
    }

    if (_limitReached) {
      _showError('You have reached your 10 submissions for today.');
      return;
    }

    if (!_formKey.currentState!.validate()) {
      _showError('Please complete the highlighted fields.');
      return;
    }

    if (_selectedCategory == null) {
      _showError('Please select a category.');
      return;
    }

    if (_designation == null) {
      _showError('Please choose a designation (Reporter, Senior Reporter or Correspondent).');
      return;
    }

    // ONLY STATE + DISTRICT ARE REQUIRED.
    if (_selectedState == null) {
      _showError('Please select a state.');
      return;
    }

    if (_selectedDistrict == null) {
      _showError('Please select a district.');
      return;
    }

    final shouldSubmit = await _showSubmitConfirmation();

    if (!shouldSubmit) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _submitting = true;
    });

    try {
      // Upload goes straight to storage via a signed URL; we get back a media id.
      String? coverMediaId;

      if (_video != null) {
        try {
          coverMediaId = _uploadedVideoId ??= await _submissionService.uploadVideo(
            _video!,
            onProgress: (p) {
              if (mounted) setState(() => _uploadProgress = p);
            },
          );
          _uploadFailed = false;
        } catch (e) {
          if (mounted) setState(() => _uploadFailed = true);
          if (e is ApiException) {
            _showFriendlyError(e); // too long, signed out…
          } else {
            _showError('The video was not uploaded. Your news is still here. Check the internet and tap Retry.');
          }
          return;
        }
      } else if (_pickedFile != null) {
        if (!identical(_uploadedBytes, _pickedBytes)) {
          _uploadedId = await _submissionService.uploadMedia(
            _pickedBytes!,
            fileName: _pickedFile!.name,
            isVideo: _isVideo,
          );
          _uploadedBytes = _pickedBytes;
        }
        coverMediaId = _uploadedId;
      }
      if (_direct && coverMediaId != null) {
        try {
          await _submissionService.waitUntilReady(coverMediaId);
        } on ApiException catch (e) {
          if (e.code == 'media_failed') {
            _uploadedBytes = null; // send it afresh next time
            _uploadedVideoId = null;
          }
          rethrow;
        }
      }

      // LGD has no city level: region = mandal.
      final regionValue = _selectedMandal ?? _selectedCity;

      final submission = NewsSubmission(
        submitterId: '',
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        category: _selectedCategory!,
        author: _authorController.text.trim(),
        designation: _designation,
        source: _sourceController.text.trim(),
        content: _isFreelancer ? '' : _descriptionController.text.trim(), // the server wants a story text from staff
        coverMediaId: coverMediaId,
        state: _selectedState!,
        district: _selectedDistrict!,
        region: regionValue,
        village: _selectedVillage,
      );

      if (_direct) {
        final story = [
          submission.title, submission.description, submission.category, submission.author, submission.designation,
          submission.source, submission.state, submission.district, submission.region, submission.village, coverMediaId,
        ].join('\u0000');
        if (_requestId == null || _requestStory != story) {
          _requestId = SubmissionService.newRequestId();
          _requestStory = story;
        }
        await _submissionService.publishDirect(submission, requestId: _requestId!);
      } else {
        await _submissionService.submitNews(submission);
      }

      if (!mounted) return;

      await _showSuccessDialog();
    } catch (e) {
      if (!mounted) return;

      _showFriendlyError(e);
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _uploadProgress = null;
        });
      }
    }
  }

  // ============================================================
  // CONFIRMATION
  // ============================================================

  Future<bool> _showSubmitConfirmation() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
          ),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.9),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),

                const SizedBox(height: 16),

                // Everything scrolls except the buttons, which stay in view.
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [

                Text(
                  _direct ? 'Publish now?' : 'Ready to submit?',
                  style: GoogleFonts.playfairDisplay(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),

                const SizedBox(height: 7),

                Text(
                  _direct
                      ? 'The story goes live for all readers at once. No approval is needed.'
                      : 'Your story will be sent to our editorial '
                          'team for review before it can be published.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    height: 1.5,
                    color: Colors.black54,
                  ),
                ),

                const SizedBox(height: 22),

                _confirmationText('Headline', _titleController, kHeadlineMaxLength, NewsFonts.title(NewsPageSpec.headlineSize)),

                const SizedBox(height: 8),

                _confirmationText('Description', _descriptionController, kDescriptionMaxLength, NewsFonts.body(NewsPageSpec.articleSize)),

                const SizedBox(height: 8),

                if (_direct) ...[
                  _confirmationRow(
                    _isVideo ? Icons.videocam_outlined : Icons.photo_outlined,
                    'Photo or video',
                    _pickedFile == null ? 'None added' : (_isVideo ? 'Video added' : 'Photo added'),
                  ),
                  const SizedBox(height: 8),
                ],

                _confirmationRow(
                  Icons.category_outlined,
                  'Category',
                  _selectedCategory ?? '-',
                ),

                const SizedBox(height: 8),

                _confirmationRow(
                  Icons.map_outlined,
                  'State',
                  _selectedState ?? '-',
                ),

                const SizedBox(height: 8),

                _confirmationRow(
                  Icons.location_on_outlined,
                  'District',
                  _selectedDistrict ?? '-',
                ),

                if (_selectedCity != null) ...[
                  const SizedBox(height: 8),
                  _confirmationRow(
                    Icons.location_city_outlined,
                    'City',
                    _selectedCity!,
                  ),
                ],

                if (_selectedMandal != null) ...[
                  const SizedBox(height: 8),
                  _confirmationRow(
                    Icons.explore_outlined,
                    'Mandal',
                    _selectedMandal!,
                  ),
                ],

                if (_selectedVillage != null) ...[
                  const SizedBox(height: 8),
                  _confirmationRow(
                    Icons.home_work_outlined,
                    'Village',
                    _selectedVillage!,
                  ),
                ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(sheetContext, false);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.black87,
                          minimumSize: const Size.fromHeight(52),
                          side: const BorderSide(color: Color(0xFFE5E5E5)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text(
                          'Edit again',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),

                    const SizedBox(width: 10),

                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(sheetContext, true);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.green,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          _direct ? 'Publish now' : 'Submit story',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    return result ?? false;
  }

  /// The whole headline or description, exactly as typed, to read before sending.
  Widget _confirmationText(String label, TextEditingController text, int max, TextStyle style) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black54)),
              LimitCounter(text, max),
            ],
          ),
          const SizedBox(height: 6),
          Text(text.text.trim(), style: style),
        ],
      ),
    );
  }

  Widget _confirmationRow(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: Colors.black54),
          const SizedBox(width: 10),
          Text(
            '$label:',
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SUCCESS DIALOG
  // ============================================================

  Future<void> _showSuccessDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: const BoxDecoration(
                    color: AppColors.greenTint,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 35,
                    color: AppColors.green,
                  ),
                ),

                const SizedBox(height: 18),

                Text(
                  _direct ? 'News published' : 'Story submitted',
                  style: GoogleFonts.playfairDisplay(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  _direct
                      ? 'Your news is live now. Readers can see it on Home and in its category.'
                      : 'Your story has been sent to the editorial '
                          'team. You will be notified when there is '
                          'an update.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    height: 1.5,
                    color: Colors.black54,
                  ),
                ),

                const SizedBox(height: 22),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);

                      Navigator.pop(context, true);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    child: const Text(
                      'DONE',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // ERROR
  // ============================================================

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: Colors.white,
                size: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.black87,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F5),

      appBar: AppBar(
        backgroundColor: const Color(0xFFF7F7F5),
        surfaceTintColor: Colors.transparent,
        elevation: 0,

        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.black87),
        ),

        titleSpacing: 0,

        title: Text(
          _direct ? 'Direct Upload' : 'Create a story',
          style: GoogleFonts.playfairDisplay(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: Colors.black,
          ),
        ),

        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MySubmissionsScreen()),
              );
            },
            icon: const Icon(Icons.history_rounded, color: Colors.black87),
            tooltip: 'My Submissions',
          ),
        ],
      ),

      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ScrollConfiguration(
            behavior: const _NoScrollbarBehavior(),
            child: ListView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
              children: [
                _buildHero(),

                const SizedBox(height: 18),

                if (!_direct) _buildUsageBanner(),

                SizedBox(height: _direct ? 8 : 26),

                _sectionHeader(
                  number: '01',
                  title: 'Story information',
                  subtitle: 'Tell us what happened and why it matters.',
                ),

                const SizedBox(height: 14),

                _buildStoryCard(),

                const SizedBox(height: 26),

                _sectionHeader(
                  number: '02',
                  title: 'Where did it happen?',
                  subtitle: 'Choose the area covered by the story.',
                ),

                const SizedBox(height: 14),

                _buildLocationCard(),

                const SizedBox(height: 26),

                _sectionHeader(
                  number: '03',
                  title: 'Source & reporter',
                  subtitle: _direct ? 'The name is shown under the news.' : 'Help our editorial team verify the information.',
                ),

                const SizedBox(height: 14),

                _buildSourceCard(),

                const SizedBox(height: 26),

                _sectionHeader(
                  number: '04',
                  title: 'Add photo or video',
                  subtitle: 'Upload a clear photo or video to accompany your story.',
                ),

                const SizedBox(height: 14),

                _buildMediaCard(),

                const SizedBox(height: 28),

                if (!_direct) ...[
                  _buildSubmissionNote(),
                  const SizedBox(height: 16),
                ],

                _buildSubmitButton(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // HERO
  // ============================================================

  Widget _buildHero() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.greenDark,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -25,
            top: -35,
            child: Container(
              width: 125,
              height: 125,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.07),
                  width: 22,
                ),
              ),
            ),
          ),

          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.edit_note_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _direct ? 'EDITOR & ADMIN ONLY' : 'NEWSROOM SUBMISSION',
                      style: GoogleFonts.inter(
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 15),

              Text(
                _direct ? 'Publish news now' : 'Have a story?',
                style: GoogleFonts.playfairDisplay(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1,
                ),
              ),

              const SizedBox(height: 7),

              Text(
                _direct
                    ? 'Fill in the news and tap Publish. It goes live at once, without anyone\'s approval.'
                    : 'Share what is happening around you. '
                        'Our editorial team will review it before publishing.',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  height: 1.5,
                  color: Colors.white70,
                ),
              ),

              const SizedBox(height: 17),

              Row(
                children: [
                  _heroInfo(_direct ? Icons.bolt_rounded : Icons.verified_outlined, _direct ? 'Live at once' : 'Editorial review'),
                  const SizedBox(width: 14),
                  _heroInfo(Icons.location_on_outlined, 'AP + Telangana'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroInfo(IconData icon, String text) {
    return Expanded(
      child: Row(
        children: [
          Icon(icon, size: 15, color: Colors.white60),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: Colors.white60,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // USAGE
  // ============================================================

  Widget _buildUsageBanner() {
    if (_loadingUsage) {
      return Container(
        height: 72,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: Colors.black54,
            ),
          ),
        ),
      );
    }

    if (!_isFreelancer) {
      return Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0xFFEFF7F1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.greenTint),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                color: AppColors.greenTint,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.all_inclusive_rounded,
                size: 19,
                color: AppColors.green,
              ),
            ),

            const SizedBox(width: 11),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No daily submission limit',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'You can submit as many stories as your role allows.',
                    style: GoogleFonts.inter(
                      fontSize: 9.5,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final progress = (_todaySubmissionCount / 10).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _limitReached ? AppColors.errorTint : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _limitReached
              ? AppColors.errorTint
              : const Color(0xFFEAEAE7),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _limitReached
                      ? AppColors.errorTint
                      : AppColors.greenTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _limitReached ? Icons.block_rounded : Icons.bolt_rounded,
                  size: 19,
                  color: _limitReached ? AppColors.error : AppColors.green,
                ),
              ),

              const SizedBox(width: 11),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Today\'s submissions',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _limitReached
                          ? 'Your daily limit has been reached.'
                          : 'You have $_remainingSubmissions '
                                'submissions remaining today.',
                      style: GoogleFonts.inter(
                        fontSize: 9.5,
                        color: _limitReached
                            ? AppColors.error
                            : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),

              Text(
                '$_todaySubmissionCount/10',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _limitReached ? AppColors.error : AppColors.green,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: Colors.black.withValues(alpha: 0.06),
              color: _limitReached ? AppColors.error : Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SECTION HEADER
  // ============================================================

  Widget _sectionHeader({
    required String number,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.green,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            number,
            style: GoogleFonts.inter(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),

        const SizedBox(width: 11),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.playfairDisplay(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: GoogleFonts.inter(fontSize: 9.5, color: Colors.black45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ============================================================
  // STORY CARD
  // ============================================================

  Widget _buildStoryCard() {
    return _formCard(
      children: [
        _textField(
          _titleController,
          'Headline',
          required: true,
          maxLines: 2,
          textStyle: NewsFonts.title(NewsPageSpec.headlineSize), // same size as on the news page
          maxLength: kHeadlineMaxLength,
          inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
          textCapitalization: TextCapitalization.sentences,
        ),

        const SizedBox(height: 2),

        _textField(
          _descriptionController,
          'Description',
          required: true,
          maxLines: 8,
          textStyle: NewsFonts.body(NewsPageSpec.articleSize), // same size as on the news page
          maxLength: kDescriptionMaxLength,
          minLength: _isFreelancer ? 10 : kDescriptionMinLength,
          maxWords: kFullStoryMaxWords,
          textCapitalization: TextCapitalization.sentences,
        ),

        const SizedBox(height: 2),

        _dropdown(
          label: 'Category',
          value: _selectedCategory,
          items: kNewsCategories,
          onChanged: (value) {
            setState(() {
              _selectedCategory = value;
            });
          },
          icon: Icons.category_outlined,
          searchHint: 'Search categories',
          emptySearchText: 'No category found',
        ),
      ],
    );
  }

  // ============================================================
  // LOCATION CARD
  // ============================================================

  Widget _buildLocationCard() {
    return _formCard(
      children: [
        // ------------------------------------------------------
        // STATE - REQUIRED
        // ------------------------------------------------------
        _dropdown(
          label: 'State *',
          value: _selectedState,
          items: kAllowedStates,
          onChanged: _selectState,
          icon: Icons.map_outlined,
          searchHint: 'Search states',
          emptySearchText: 'No state found',
        ),

        const SizedBox(height: 12),

        // ------------------------------------------------------
        // DISTRICT - REQUIRED
        // ------------------------------------------------------
        _dropdown(
          label: 'District *',
          value: _selectedDistrict,
          items: _districtOptions,
          enabled: _selectedState != null,
          onChanged: _selectDistrict,
          icon: Icons.location_on_outlined,
          searchHint: 'Search districts',
          emptySearchText: 'No district found',
        ),

        const SizedBox(height: 12),

        // ------------------------------------------------------
        // CITY - OPTIONAL
        // ------------------------------------------------------
        _dropdown(
          label: 'City',
          value: _selectedCity,
          items: _cityOptions,
          enabled: _selectedDistrict != null && _cityOptions.isNotEmpty,
          onChanged: _selectCity,
          icon: Icons.location_city_outlined,
          searchHint: 'Search cities',
          emptySearchText: 'No city found',
        ),

        const SizedBox(height: 12),

        // ------------------------------------------------------
        // MANDAL / REGION - OPTIONAL
        // ------------------------------------------------------
        _dropdown(
          label: 'Mandal / Region',
          value: _selectedMandal,
          items: _mandalOptions,
          enabled: _selectedDistrict != null && _mandalOptions.isNotEmpty,
          onChanged: _selectMandal,
          icon: Icons.explore_outlined,
          searchHint: 'Search Mandals / Regions',
          emptySearchText: 'No Mandal found',
        ),

        const SizedBox(height: 12),

        // ------------------------------------------------------
        // VILLAGE / LOCALITY - OPTIONAL
        // ------------------------------------------------------
        _dropdown(
          label: 'Village / Locality',
          value: _selectedVillage,
          items: _villageOptions,
          enabled: _selectedMandal != null && _villageOptions.isNotEmpty,
          onChanged: _selectVillage,
          icon: Icons.home_work_outlined,
          searchHint: 'Search villages / localities',
          emptySearchText: 'No village found',
        ),

        const SizedBox(height: 8),

        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.info_outline_rounded,
              size: 14,
              color: Colors.black38,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'State and district are required. '
                'City, Mandal / Region and Village / Locality are optional.',
                style: GoogleFonts.inter(
                  fontSize: 9,
                  height: 1.35,
                  color: Colors.black45,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDesignationPicker() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Designation *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black54)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final e in kAuthorDesignations.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _designation == e.key,
                  onSelected: (_) => setState(() => _designation = e.key),
                  labelStyle: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _designation == e.key ? Colors.white : Colors.black87,
                  ),
                  selectedColor: AppColors.green,
                  backgroundColor: const Color(0xFFF2F2EF),
                  showCheckmark: false,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SOURCE CARD
  // ============================================================

  Widget _buildSourceCard() {
    return _formCard(
      children: [
        _textField(
          _sourceController,
          'Source',
          maxLength: 200,
          required: true,
          prefixIcon: Icons.link_rounded,
          hint: 'Example: Local resident, official statement...',
        ),

        const SizedBox(height: 2),

        _textField(
          _authorController,
          'Author / Reporter',
          maxLength: 120,
          required: true,
          prefixIcon: Icons.person_outline_rounded,
          hint: 'Name of the person reporting this story',
        ),

        const SizedBox(height: 4),
        _buildDesignationPicker(),

        const SizedBox(height: 3),

        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F7F5),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.shield_outlined,
                size: 16,
                color: Colors.black54,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _direct
                      ? 'The source is saved with the news.'
                      : 'Your submission will be reviewed by the '
                          'editorial team before publication.',
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    height: 1.35,
                    color: Colors.black54,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ============================================================
  // MEDIA CARD (PHOTO & VIDEO)
  // ============================================================

  Widget _buildMediaCard() {
    return Column(
      children: [
        if (_pickedFile == null)
          _buildEmptyMediaPickerState()
        else
          _buildMediaPreview(),

        const SizedBox(height: 12),

        _buildMediaRequirements(),
      ],
    );
  }

  Widget _buildEmptyMediaPickerState() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5E5E2)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.add_photo_alternate_outlined, color: Colors.black87),
                  label: Text(
                    'Upload Photo',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13, color: Colors.black87),
                  ),
                  onPressed: _submitting ? null : () => _pickPhoto(source: ImageSource.gallery),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.videocam_outlined, color: AppColors.green),
                  label: Text(
                    'Upload Video',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.green),
                  ),
                  onPressed: _submitting ? null : () => _pickVideo(source: ImageSource.gallery),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: _submitting ? null : _showMediaPickerModal,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              child: Text(
                'More Options (Camera / Formats)',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaPreview() {
    final fileName = _pickedFile!.name;

    return Container(
      width: double.infinity,
      height: 220,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Media Player / Image Viewer
          if (!_isVideo)
            Image.memory(_pickedBytes!, fit: BoxFit.cover)
          else if (kIsWeb)
            const Center(child: Icon(Icons.videocam_rounded, color: Colors.white70, size: 56))
          else
            AppMediaViewer(
              file: File(_video?.path ?? _pickedFile!.path),
              fit: BoxFit.contain, // show the whole video
              autoPlay: true,
              looping: true,
              showControls: true,
            ),

          // Top action buttons: Change & Remove
          Positioned(
            top: 10,
            right: 10,
            child: Row(
              children: [
                _imageAction(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Change media',
                  onTap: _submitting ? () {} : _showMediaPickerModal,
                ),
                const SizedBox(width: 7),
                _imageAction(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Remove media',
                  onTap: _submitting ? () {} : _removeMedia,
                ),
              ],
            ),
          ),

          // Bottom label
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isVideo ? Icons.videocam_rounded : Icons.photo_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _isVideo ? 'Video Selected ($fileName)' : 'Photo Selected ($fileName)',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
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

  Widget _buildMediaRequirements() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline_rounded, size: 15, color: Colors.black54),
              const SizedBox(width: 6),
              Text(
                'Media Guidelines:',
                style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.black87),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '• Photos: JPG, PNG, WEBP (up to $kMaxImageSizeMb MB)\n'
            '• Videos: up to ${kMaxVideoLength.inSeconds} seconds. Longer ones can be trimmed after you choose them.\n'
            '• Ensure you hold rights or have permission to publish the media.',
            style: GoogleFonts.inter(fontSize: 10, height: 1.4, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _imageAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.70),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: 18, color: Colors.white),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // SUBMISSION NOTE
  // ============================================================

  Widget _buildSubmissionNote() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withValues(alpha: 0.045)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: Color(0xFFF1F1EF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.fact_check_outlined,
              size: 17,
              color: Colors.black54,
            ),
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Before you submit',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Make sure the information is accurate. '
                  'An editor will verify and review your story '
                  'before it is published.',
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    height: 1.4,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SUBMIT BUTTON
  // ============================================================

  Widget _buildSubmitButton() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            onPressed: (_submitting || _limitReached) ? null : _handleSubmit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.green,
              disabledBackgroundColor: Colors.black12,
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.black38,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: _uploadProgress != null
                ? Text(
                    'UPLOADING VIDEO ${(_uploadProgress! * 100).round()}%',
                    style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.black87),
                  )
                : _submitting
                ? const SizedBox(
                    width: 21,
                    height: 21,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _limitReached
                            ? Icons.block_rounded
                            : Icons.send_rounded,
                        size: 17,
                      ),
                      const SizedBox(width: 9),
                      Text(
                        _limitReached
                            ? 'DAILY LIMIT REACHED'
                            : _uploadFailed
                                ? 'RETRY'
                                : _direct
                                    ? 'PUBLISH NOW'
                                    : 'SUBMIT FOR EDITORIAL REVIEW',
                        style: GoogleFonts.inter(
                          fontSize: _direct ? 14 : 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
          ),
        ),

        const SizedBox(height: 10),

        Text(
          _limitReached
              ? 'You can submit again tomorrow.'
              : _direct
                  ? 'You will see everything once more before it goes live.'
                  : 'Your story will be reviewed before publication.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(fontSize: 9, color: Colors.black38),
        ),
      ],
    );
  }

  // ============================================================
  // FORM CARD
  // ============================================================

  Widget _formCard({required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.black.withValues(alpha: 0.045)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  // ============================================================
  // TEXT FIELD
  // ============================================================

  Widget _textField(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    required int maxLength,
    int? maxWords,
    int? minLength,
    String? hint,
    IconData? prefixIcon,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter> inputFormatters = const [],
    TextStyle? textStyle,
  }) {
    return TextFormField(
      controller: controller,
      minLines: maxLines > 1 ? maxLines : null,
      maxLines: maxLines > 1 ? null : 1, // story boxes grow, so all the text can be read
      inputFormatters: [...inputFormatters, TextLimit(maxLength, maxWords: maxWords)], // over the limit nothing is added
      textCapitalization: textCapitalization,
      style: textStyle ??
          GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.black87,
          ),
      cursorColor: AppColors.green,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        hintText: hint,
        hintStyle: GoogleFonts.inter(fontSize: 11, color: Colors.black26),
        labelStyle: GoogleFonts.inter(fontSize: 11, color: Colors.black45),
        floatingLabelStyle: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.black87,
        ),
        prefixIcon: prefixIcon == null
            ? null
            : Icon(prefixIcon, size: 18, color: Colors.black38),
        filled: true,
        fillColor: const Color(0xFFF8F8F6),
        counter: maxLines > 1 ? LimitCounter(controller, maxLength) : null,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: maxLines > 1 ? 14 : 0,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Colors.black12, width: 1),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: AppColors.errorSoft),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: AppColors.error),
        ),
      ),
      validator: required
          ? (value) {
              if (value == null || value.trim().isEmpty) {
                return '$label is required';
              }
              if (minLength != null && value.trim().length < minLength) {
                return 'Please write at least $minLength characters';
              }
              if (value.length > maxLength) {
                return 'At most $maxLength characters';
              }

              return null;
            }
          : null,
    );
  }

  // ============================================================
  // SEARCHABLE DROPDOWN
  // ============================================================

  Widget _dropdown({
    required String label,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    required IconData icon,
    String searchHint = 'Search',
    String emptySearchText = 'No results found',
    bool enabled = true,
  }) {
    final safeValue = value != null && items.contains(value) ? value : null;

    return DropdownMenu<String>(
      width: double.infinity,
      enabled: enabled,
      initialSelection: safeValue,
      requestFocusOnTap: true,
      enableFilter: true,
      enableSearch: true,
      menuHeight: 300,
      expandedInsets: EdgeInsets.zero,
      hintText: label,
      label: Text(label),
      leadingIcon: Icon(
        icon,
        size: 18,
        color: enabled ? Colors.black38 : Colors.black26,
      ),
      trailingIcon: const Icon(
        Icons.keyboard_arrow_down_rounded,
        size: 20,
        color: Colors.black45,
      ),
      selectedTrailingIcon: const Icon(
        Icons.keyboard_arrow_up_rounded,
        size: 20,
        color: Colors.black45,
      ),
      searchCallback: (entries, query) {
        final normalizedQuery = query.trim().toLowerCase();

        if (normalizedQuery.isEmpty) {
          return null;
        }

        for (var index = 0; index < entries.length; index++) {
          final label = entries[index].label.toLowerCase();

          if (label.contains(normalizedQuery)) {
            return index;
          }
        }

        return null;
      },
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: enabled ? const Color(0xFFF8F8F6) : const Color(0xFFF1F1EF),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Colors.black12),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        labelStyle: GoogleFonts.inter(fontSize: 11, color: Colors.black45),
        floatingLabelStyle: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.black87,
        ),
      ),
      menuStyle: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        elevation: const WidgetStatePropertyAll(8),
        maximumSize: const WidgetStatePropertyAll(Size(double.infinity, 300)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      dropdownMenuEntries: items
          .map((item) => DropdownMenuEntry<String>(value: item, label: item))
          .toList(),
      onSelected: enabled ? onChanged : null,
    );
  }

  // ============================================================
  // HIDE SCROLLBAR
  // ============================================================

  // This is intentionally kept as a separate ScrollBehavior so
  // the form stays visually clean on platforms that display
  // scrollbar overlays.
}

// ============================================================
// NO SCROLLBAR
// ============================================================

class _NoScrollbarBehavior extends ScrollBehavior {
  const _NoScrollbarBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}