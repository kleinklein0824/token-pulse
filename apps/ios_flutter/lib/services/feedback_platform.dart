import 'feedback_platform_base.dart';
import 'feedback_platform_stub.dart'
    if (dart.library.io) 'feedback_platform_io.dart'
    if (dart.library.js_interop) 'feedback_platform_web.dart' as impl;

export 'feedback_platform_base.dart';

/// Creates the platform-specific feedback sink (Web / iOS / Windows).
FeedbackPlatform createFeedbackPlatform() => impl.createFeedbackPlatform();
