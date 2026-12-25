import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'chatflex_localizations_ar.dart';
import 'chatflex_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of ChatFlexLocalizations
/// returned by `ChatFlexLocalizations.of(context)`.
///
/// Applications need to include `ChatFlexLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/chatflex_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: ChatFlexLocalizations.localizationsDelegates,
///   supportedLocales: ChatFlexLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the ChatFlexLocalizations.supportedLocales
/// property.
abstract class ChatFlexLocalizations {
  ChatFlexLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static ChatFlexLocalizations of(BuildContext context) {
    return Localizations.of<ChatFlexLocalizations>(
      context,
      ChatFlexLocalizations,
    )!;
  }

  static const LocalizationsDelegate<ChatFlexLocalizations> delegate =
      _ChatFlexLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// No description provided for @preview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get preview;

  /// No description provided for @overview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// No description provided for @operations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get operations;

  /// No description provided for @users.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get users;

  /// No description provided for @models.
  ///
  /// In en, this message translates to:
  /// **'Models'**
  String get models;

  /// No description provided for @plansUsage.
  ///
  /// In en, this message translates to:
  /// **'Plans and usage'**
  String get plansUsage;

  /// No description provided for @agents.
  ///
  /// In en, this message translates to:
  /// **'AI employees'**
  String get agents;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @adminWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Admin workspace'**
  String get adminWorkspace;

  /// No description provided for @administration.
  ///
  /// In en, this message translates to:
  /// **'Administration'**
  String get administration;

  /// No description provided for @developmentEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Development environment'**
  String get developmentEnvironment;

  /// No description provided for @menu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menu;

  /// No description provided for @demo.
  ///
  /// In en, this message translates to:
  /// **'Demo'**
  String get demo;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get logout;

  /// No description provided for @dashboardWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome to ChatFlex Admin'**
  String get dashboardWelcome;

  /// No description provided for @dashboardIntro.
  ///
  /// In en, this message translates to:
  /// **'Monitor platform activity and operations in one place.'**
  String get dashboardIntro;

  /// No description provided for @accountsPending.
  ///
  /// In en, this message translates to:
  /// **'Available when account reporting is connected'**
  String get accountsPending;

  /// No description provided for @conversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversations;

  /// No description provided for @conversationMetricsPending.
  ///
  /// In en, this message translates to:
  /// **'Available when conversation reporting is connected'**
  String get conversationMetricsPending;

  /// No description provided for @demoOperations.
  ///
  /// In en, this message translates to:
  /// **'Demo operations'**
  String get demoOperations;

  /// No description provided for @liveLogBelow.
  ///
  /// In en, this message translates to:
  /// **'Live log below'**
  String get liveLogBelow;

  /// No description provided for @revenue.
  ///
  /// In en, this message translates to:
  /// **'Revenue'**
  String get revenue;

  /// No description provided for @paymentsDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Payments are not connected'**
  String get paymentsDisconnected;

  /// No description provided for @recentOperations.
  ///
  /// In en, this message translates to:
  /// **'Recent operations'**
  String get recentOperations;

  /// No description provided for @localDemoData.
  ///
  /// In en, this message translates to:
  /// **'Demo data from the local server'**
  String get localDemoData;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @operationsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load operations. Check that the local server is running.'**
  String get operationsLoadError;

  /// No description provided for @noDemoOperations.
  ///
  /// In en, this message translates to:
  /// **'No demo operations yet.'**
  String get noDemoOperations;

  /// No description provided for @pageInDevelopment.
  ///
  /// In en, this message translates to:
  /// **'This page is in development.'**
  String get pageInDevelopment;

  /// No description provided for @serverModels.
  ///
  /// In en, this message translates to:
  /// **'Models available from the server'**
  String get serverModels;

  /// No description provided for @catalogReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read only catalog. Manage free OpenRouter routing and limits in the panel above. Provider keys and paid plans are managed separately.'**
  String get catalogReadOnly;

  /// No description provided for @refreshCatalog.
  ///
  /// In en, this message translates to:
  /// **'Refresh catalog'**
  String get refreshCatalog;

  /// No description provided for @modelsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load models. Check the server connection and try again.'**
  String get modelsLoadError;

  /// No description provided for @noModels.
  ///
  /// In en, this message translates to:
  /// **'No models are configured yet.'**
  String get noModels;

  /// No description provided for @free.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get free;

  /// No description provided for @unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get unavailable;

  /// No description provided for @providerDependent.
  ///
  /// In en, this message translates to:
  /// **'Depends on provider'**
  String get providerDependent;

  /// No description provided for @adminLoginError.
  ///
  /// In en, this message translates to:
  /// **'Could not sign in. Check your credentials, account access and connection.'**
  String get adminLoginError;

  /// No description provided for @sessionLogoutError.
  ///
  /// In en, this message translates to:
  /// **'Could not end the session. Check your connection and try again.'**
  String get sessionLogoutError;

  /// No description provided for @ownerWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Owner workspace'**
  String get ownerWorkspace;

  /// No description provided for @adminLoginIntro.
  ///
  /// In en, this message translates to:
  /// **'Sign in with an administrator account to manage ChatFlex.'**
  String get adminLoginIntro;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get email;

  /// No description provided for @invalidEmail.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address'**
  String get invalidEmail;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @passwordRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get passwordRequired;

  /// No description provided for @adminLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Admin'**
  String get adminLogin;

  /// No description provided for @adminAccessHint.
  ///
  /// In en, this message translates to:
  /// **'Admin access is granted on the server to an existing account.'**
  String get adminAccessHint;

  /// No description provided for @invoicePrompt.
  ///
  /// In en, this message translates to:
  /// **'Explain this invoice'**
  String get invoicePrompt;

  /// No description provided for @imageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Choose an image no larger than 5 MB.'**
  String get imageTooLarge;

  /// No description provided for @imageOpenError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the image. Try again.'**
  String get imageOpenError;

  /// No description provided for @demoExecuteError.
  ///
  /// In en, this message translates to:
  /// **'Could not run the demo. Check the server or balance and try again.'**
  String get demoExecuteError;

  /// No description provided for @imageQuestionRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose an image and enter your question first.'**
  String get imageQuestionRequired;

  /// No description provided for @quoteLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not get an estimate. Check that the local server is running and try again.'**
  String get quoteLoadError;

  /// No description provided for @invoiceDemo.
  ///
  /// In en, this message translates to:
  /// **'Invoice demo'**
  String get invoiceDemo;

  /// No description provided for @invoiceStart.
  ///
  /// In en, this message translates to:
  /// **'Start with your invoice image'**
  String get invoiceStart;

  /// No description provided for @invoiceIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose an image and ask a question to get a demo estimate before continuing.'**
  String get invoiceIntro;

  /// No description provided for @chooseImage.
  ///
  /// In en, this message translates to:
  /// **'Choose an image'**
  String get chooseImage;

  /// No description provided for @questionLabel.
  ///
  /// In en, this message translates to:
  /// **'What would you like to know?'**
  String get questionLabel;

  /// No description provided for @calculateEstimate.
  ///
  /// In en, this message translates to:
  /// **'Calculate estimate'**
  String get calculateEstimate;

  /// No description provided for @demoImageDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Demo balance only. This operation does not analyze the image.'**
  String get demoImageDisclaimer;

  /// No description provided for @approveDemo.
  ///
  /// In en, this message translates to:
  /// **'Approve and run demo'**
  String get approveDemo;

  /// No description provided for @httpsRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign-in requires a secure HTTPS connection.'**
  String get httpsRequired;

  /// No description provided for @loginError.
  ///
  /// In en, this message translates to:
  /// **'Could not sign in. Check your credentials or server connection and try again.'**
  String get loginError;

  /// No description provided for @firstStep.
  ///
  /// In en, this message translates to:
  /// **'Your first step'**
  String get firstStep;

  /// No description provided for @yourSpaceAwaits.
  ///
  /// In en, this message translates to:
  /// **'Your space awaits'**
  String get yourSpaceAwaits;

  /// No description provided for @welcomeChatFlex.
  ///
  /// In en, this message translates to:
  /// **'Welcome to ChatFlex'**
  String get welcomeChatFlex;

  /// No description provided for @welcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get welcomeBack;

  /// No description provided for @registerIntro.
  ///
  /// In en, this message translates to:
  /// **'Create an account and keep all your conversations in one place.'**
  String get registerIntro;

  /// No description provided for @loginIntro.
  ///
  /// In en, this message translates to:
  /// **'Sign in and pick up where you left off.'**
  String get loginIntro;

  /// No description provided for @name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get name;

  /// No description provided for @nameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your name'**
  String get nameRequired;

  /// No description provided for @passwordMinimum.
  ///
  /// In en, this message translates to:
  /// **'At least 12 characters'**
  String get passwordMinimum;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @invalidPassword.
  ///
  /// In en, this message translates to:
  /// **'Check your password'**
  String get invalidPassword;

  /// No description provided for @createAccount.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get createAccount;

  /// No description provided for @login.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get login;

  /// No description provided for @alreadyHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get alreadyHaveAccount;

  /// No description provided for @newAccount.
  ///
  /// In en, this message translates to:
  /// **'Create a new account'**
  String get newAccount;

  /// No description provided for @otherMethods.
  ///
  /// In en, this message translates to:
  /// **'Other ways to sign in'**
  String get otherMethods;

  /// No description provided for @continueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get continueWithGoogle;

  /// No description provided for @continueWithApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get continueWithApple;

  /// No description provided for @socialSignInError.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t finish signing you in. Please try again.'**
  String get socialSignInError;

  /// No description provided for @socialEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Please allow sharing your email so we can continue.'**
  String get socialEmailRequired;

  /// No description provided for @socialUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This option isn\'t available right now. Try again later or use your email.'**
  String get socialUnavailable;

  /// No description provided for @deviceTheme.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get deviceTheme;

  /// No description provided for @deviceThemeHint.
  ///
  /// In en, this message translates to:
  /// **'Follow your device settings'**
  String get deviceThemeHint;

  /// No description provided for @warmTheme.
  ///
  /// In en, this message translates to:
  /// **'Warm'**
  String get warmTheme;

  /// No description provided for @warmThemeHint.
  ///
  /// In en, this message translates to:
  /// **'Calm daylight colors'**
  String get warmThemeHint;

  /// No description provided for @darkTheme.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get darkTheme;

  /// No description provided for @carbonOrange.
  ///
  /// In en, this message translates to:
  /// **'Carbon Orange'**
  String get carbonOrange;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @savedOnDevice.
  ///
  /// In en, this message translates to:
  /// **'Your choice is saved on this device.'**
  String get savedOnDevice;

  /// No description provided for @appearanceSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save your appearance. Try again.'**
  String get appearanceSaveError;

  /// No description provided for @aiEmployee.
  ///
  /// In en, this message translates to:
  /// **'AI employee'**
  String get aiEmployee;

  /// No description provided for @agentTitle.
  ///
  /// In en, this message translates to:
  /// **'Create an employee that learns your business'**
  String get agentTitle;

  /// No description provided for @agentIntro.
  ///
  /// In en, this message translates to:
  /// **'Define its role, permissions, channels and when it needs your approval. This is a local preview; WhatsApp and phone calls are not connected.'**
  String get agentIntro;

  /// No description provided for @whatsappBusiness.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp Business'**
  String get whatsappBusiness;

  /// No description provided for @whatsappHint.
  ///
  /// In en, this message translates to:
  /// **'Send and reply only within templates and permissions you approve.'**
  String get whatsappHint;

  /// No description provided for @scheduling.
  ///
  /// In en, this message translates to:
  /// **'Follow-up and scheduling'**
  String get scheduling;

  /// No description provided for @schedulingHint.
  ///
  /// In en, this message translates to:
  /// **'Track tasks and reminders, with quiet hours and an immediate stop control.'**
  String get schedulingHint;

  /// No description provided for @voiceCalls.
  ///
  /// In en, this message translates to:
  /// **'Voice calls'**
  String get voiceCalls;

  /// No description provided for @voiceCallsHint.
  ///
  /// In en, this message translates to:
  /// **'Calls through an official telephony provider, with consent, disclosure and a complete audit log.'**
  String get voiceCallsHint;

  /// No description provided for @mcpTools.
  ///
  /// In en, this message translates to:
  /// **'MCP and desktop tools'**
  String get mcpTools;

  /// No description provided for @mcpToolsHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to specific desktop tools without unrestricted access.'**
  String get mcpToolsHint;

  /// No description provided for @agentPlanned.
  ///
  /// In en, this message translates to:
  /// **'Implementation is planned after the first paid workflow.'**
  String get agentPlanned;

  /// No description provided for @createDemoAgent.
  ///
  /// In en, this message translates to:
  /// **'Create a demo employee'**
  String get createDemoAgent;

  /// No description provided for @currentUtcWeek.
  ///
  /// In en, this message translates to:
  /// **'Current week · UTC'**
  String get currentUtcWeek;

  /// No description provided for @yourUsage.
  ///
  /// In en, this message translates to:
  /// **'Your usage'**
  String get yourUsage;

  /// No description provided for @refreshUsage.
  ///
  /// In en, this message translates to:
  /// **'Refresh usage'**
  String get refreshUsage;

  /// No description provided for @usageIntro.
  ///
  /// In en, this message translates to:
  /// **'Saved replies and token counts reported by the provider.'**
  String get usageIntro;

  /// No description provided for @usageSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to view your usage.'**
  String get usageSignIn;

  /// No description provided for @usageLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load usage. Check your connection and select Refresh.'**
  String get usageLoadError;

  /// No description provided for @usageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Usage data is unavailable'**
  String get usageUnavailable;

  /// No description provided for @weeklyReplies.
  ///
  /// In en, this message translates to:
  /// **'Saved replies this week'**
  String get weeklyReplies;

  /// No description provided for @notAvailableYet.
  ///
  /// In en, this message translates to:
  /// **'Not available yet'**
  String get notAvailableYet;

  /// No description provided for @providerTokens.
  ///
  /// In en, this message translates to:
  /// **'Provider-reported tokens'**
  String get providerTokens;

  /// No description provided for @unavailableFeminine.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get unavailableFeminine;

  /// No description provided for @planLimit.
  ///
  /// In en, this message translates to:
  /// **'Plan limit'**
  String get planLimit;

  /// No description provided for @plansPayments.
  ///
  /// In en, this message translates to:
  /// **'Plans and payments'**
  String get plansPayments;

  /// No description provided for @paymentsPlanned.
  ///
  /// In en, this message translates to:
  /// **'In development. Payments are not available yet.'**
  String get paymentsPlanned;

  /// No description provided for @searchConversations.
  ///
  /// In en, this message translates to:
  /// **'Search conversations'**
  String get searchConversations;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search titles or words in messages'**
  String get searchHint;

  /// No description provided for @searchError.
  ///
  /// In en, this message translates to:
  /// **'Could not search. Check your connection and try again.'**
  String get searchError;

  /// No description provided for @searchStart.
  ///
  /// In en, this message translates to:
  /// **'Enter a word to search your saved conversations.'**
  String get searchStart;

  /// No description provided for @searchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching conversations.'**
  String get searchEmpty;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @mutedPreview.
  ///
  /// In en, this message translates to:
  /// **'Muted · Preview'**
  String get mutedPreview;

  /// No description provided for @listeningStatus.
  ///
  /// In en, this message translates to:
  /// **'Listening…'**
  String get listeningStatus;

  /// No description provided for @thinkingStatus.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get thinkingStatus;

  /// No description provided for @speakingStatus.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex is speaking'**
  String get speakingStatus;

  /// No description provided for @voicePreview.
  ///
  /// In en, this message translates to:
  /// **'Preview only · Voice is not connected'**
  String get voicePreview;

  /// No description provided for @animationStates.
  ///
  /// In en, this message translates to:
  /// **'Preview animation states'**
  String get animationStates;

  /// No description provided for @listening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get listening;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get thinking;

  /// No description provided for @speaking.
  ///
  /// In en, this message translates to:
  /// **'Speaking'**
  String get speaking;

  /// No description provided for @motion.
  ///
  /// In en, this message translates to:
  /// **'Motion'**
  String get motion;

  /// No description provided for @unmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get unmute;

  /// No description provided for @mute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get mute;

  /// No description provided for @updateLinkError.
  ///
  /// In en, this message translates to:
  /// **'Could not open the update link. Try again.'**
  String get updateLinkError;

  /// No description provided for @updateRequired.
  ///
  /// In en, this message translates to:
  /// **'Update required'**
  String get updateRequired;

  /// No description provided for @updateIntro.
  ///
  /// In en, this message translates to:
  /// **'Update ChatFlex to continue with the latest improvements.'**
  String get updateIntro;

  /// No description provided for @updateApp.
  ///
  /// In en, this message translates to:
  /// **'Update app'**
  String get updateApp;

  /// No description provided for @updateLinkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The update link is unavailable. Contact support.'**
  String get updateLinkUnavailable;

  /// No description provided for @checkAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get checkAgain;

  /// No description provided for @webLoginPlanned.
  ///
  /// In en, this message translates to:
  /// **'Web sign-in is in development. Use the mobile or desktop app for now.'**
  String get webLoginPlanned;

  /// No description provided for @localLogoutOnly.
  ///
  /// In en, this message translates to:
  /// **'Signed out on this device, but the server session could not be revoked because of a connection issue.'**
  String get localLogoutOnly;

  /// No description provided for @logoutError.
  ///
  /// In en, this message translates to:
  /// **'Could not sign out. Check your connection and try again.'**
  String get logoutError;

  /// No description provided for @guestMessagesUnsaved.
  ///
  /// In en, this message translates to:
  /// **'Earlier guest messages were not saved. Start a new conversation to save future messages.'**
  String get guestMessagesUnsaved;

  /// No description provided for @sessionSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save your session or load conversations. Try again.'**
  String get sessionSaveError;

  /// No description provided for @reopenConversation.
  ///
  /// In en, this message translates to:
  /// **'Reopen the conversation to check the result.'**
  String get reopenConversation;

  /// No description provided for @conversationLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the conversation.'**
  String get conversationLoadError;

  /// No description provided for @previousMessagePending.
  ///
  /// In en, this message translates to:
  /// **'Retry the previous message or start a new conversation.'**
  String get previousMessagePending;

  /// No description provided for @guestPreview.
  ///
  /// In en, this message translates to:
  /// **'This is a local preview. Sign in to use your account assistant and save conversations.'**
  String get guestPreview;

  /// No description provided for @preparingReply.
  ///
  /// In en, this message translates to:
  /// **'Preparing a reply…'**
  String get preparingReply;

  /// No description provided for @thinkingReply.
  ///
  /// In en, this message translates to:
  /// **'Thinking it through… 🤔'**
  String get thinkingReply;

  /// No description provided for @calculatingEstimate.
  ///
  /// In en, this message translates to:
  /// **'Calculating a demo estimate…'**
  String get calculatingEstimate;

  /// No description provided for @quoteError.
  ///
  /// In en, this message translates to:
  /// **'Could not calculate the estimate. Check the server and try again.'**
  String get quoteError;

  /// No description provided for @historyRefreshError.
  ///
  /// In en, this message translates to:
  /// **'Your message was saved, but the conversation list could not be refreshed.'**
  String get historyRefreshError;

  /// No description provided for @replyRetrySafe.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm the reply. You can safely retry.'**
  String get replyRetrySafe;

  /// No description provided for @requestFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not complete the request. Start a new conversation to try again.'**
  String get requestFailed;

  /// No description provided for @invalidImage.
  ///
  /// In en, this message translates to:
  /// **'Choose a valid image no larger than 5 MB.'**
  String get invalidImage;

  /// No description provided for @executeError.
  ///
  /// In en, this message translates to:
  /// **'Could not run the operation. Check the balance and server, then try again.'**
  String get executeError;

  /// No description provided for @addImage.
  ///
  /// In en, this message translates to:
  /// **'Add an image'**
  String get addImage;

  /// No description provided for @imageDemoHint.
  ///
  /// In en, this message translates to:
  /// **'Try uploading an image and estimating the cost'**
  String get imageDemoHint;

  /// No description provided for @file.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get file;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// No description provided for @yourAiSpace.
  ///
  /// In en, this message translates to:
  /// **'Your space for AI'**
  String get yourAiSpace;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get newConversation;

  /// No description provided for @searchSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to search your saved conversations.'**
  String get searchSignIn;

  /// No description provided for @noSavedConversations.
  ///
  /// In en, this message translates to:
  /// **'No saved conversations yet.'**
  String get noSavedConversations;

  /// No description provided for @conversationPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Your conversations will appear here.'**
  String get conversationPlaceholder;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @saveConversations.
  ///
  /// In en, this message translates to:
  /// **'Save your conversations'**
  String get saveConversations;

  /// No description provided for @manageSession.
  ///
  /// In en, this message translates to:
  /// **'Manage session'**
  String get manageSession;

  /// No description provided for @usagePlan.
  ///
  /// In en, this message translates to:
  /// **'Usage and plan'**
  String get usagePlan;

  /// No description provided for @inDevelopment.
  ///
  /// In en, this message translates to:
  /// **'In development'**
  String get inDevelopment;

  /// No description provided for @usage.
  ///
  /// In en, this message translates to:
  /// **'Usage'**
  String get usage;

  /// No description provided for @loadingConversation.
  ///
  /// In en, this message translates to:
  /// **'Loading conversation'**
  String get loadingConversation;

  /// No description provided for @howCanWeHelp.
  ///
  /// In en, this message translates to:
  /// **'How can we help?'**
  String get howCanWeHelp;

  /// No description provided for @chatIntro.
  ///
  /// In en, this message translates to:
  /// **'Tell us what you need, in your own words.'**
  String get chatIntro;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @removeImage.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get removeImage;

  /// No description provided for @messagePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Write a message…'**
  String get messagePlaceholder;

  /// No description provided for @addAttachment.
  ///
  /// In en, this message translates to:
  /// **'Add attachment'**
  String get addAttachment;

  /// No description provided for @automaticSelection.
  ///
  /// In en, this message translates to:
  /// **'Automatic selection'**
  String get automaticSelection;

  /// No description provided for @modelSelectionPending.
  ///
  /// In en, this message translates to:
  /// **'Model selection will be available when the provider is connected.'**
  String get modelSelectionPending;

  /// No description provided for @autoModel.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get autoModel;

  /// No description provided for @voiceConversation.
  ///
  /// In en, this message translates to:
  /// **'Voice conversation'**
  String get voiceConversation;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @chatFooter.
  ///
  /// In en, this message translates to:
  /// **'Check important answers'**
  String get chatFooter;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save your language. Try again.'**
  String get languageSaveError;

  /// No description provided for @languageAppearance.
  ///
  /// In en, this message translates to:
  /// **'Language and appearance'**
  String get languageAppearance;

  /// No description provided for @modelLocalDescription.
  ///
  /// In en, this message translates to:
  /// **'Local model for developing and testing the user experience at no cost.'**
  String get modelLocalDescription;

  /// No description provided for @modelVoiceDescription.
  ///
  /// In en, this message translates to:
  /// **'Demo catalog entry for the live voice workflow.'**
  String get modelVoiceDescription;

  /// No description provided for @modelOpenAiDescription.
  ///
  /// In en, this message translates to:
  /// **'Text model connected through the server.'**
  String get modelOpenAiDescription;

  /// No description provided for @modelFreeDescription.
  ///
  /// In en, this message translates to:
  /// **'Text preview with a free model. Availability and limits may change.'**
  String get modelFreeDescription;

  /// No description provided for @demoResult.
  ///
  /// In en, this message translates to:
  /// **'Demo result: the invoice image was received. Image analysis is not connected yet.'**
  String get demoResult;

  /// No description provided for @demoOperation.
  ///
  /// In en, this message translates to:
  /// **'Demo operation #{id}'**
  String demoOperation(Object id);

  /// No description provided for @balanceAfter.
  ///
  /// In en, this message translates to:
  /// **'Balance after operation: {count} units'**
  String balanceAfter(Object count);

  /// No description provided for @unitsDeducted.
  ///
  /// In en, this message translates to:
  /// **'−{count} units'**
  String unitsDeducted(Object count);

  /// No description provided for @invoiceEstimate.
  ///
  /// In en, this message translates to:
  /// **'Estimate: {count} demo units'**
  String invoiceEstimate(Object count);

  /// No description provided for @demoBalanceRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining demo balance: {count} units'**
  String demoBalanceRemaining(Object count);

  /// No description provided for @weeklyReplyCount.
  ///
  /// In en, this message translates to:
  /// **'Saved replies this week: {count}'**
  String weeklyReplyCount(Object count);

  /// No description provided for @measuredRepliesHint.
  ///
  /// In en, this message translates to:
  /// **'From {count} replies only. This is not a billing statement or a plan percentage.'**
  String measuredRepliesHint(Object count);

  /// No description provided for @inputTokens.
  ///
  /// In en, this message translates to:
  /// **'Input: {count}'**
  String inputTokens(Object count);

  /// No description provided for @outputTokens.
  ///
  /// In en, this message translates to:
  /// **'Output: {count}'**
  String outputTokens(Object count);

  /// No description provided for @octopusSemantics.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex, {status}'**
  String octopusSemantics(Object status);

  /// No description provided for @logoutNamed.
  ///
  /// In en, this message translates to:
  /// **'Sign out · {name}'**
  String logoutNamed(Object name);

  /// No description provided for @accountNamed.
  ///
  /// In en, this message translates to:
  /// **'Account · {name}'**
  String accountNamed(Object name);

  /// No description provided for @chatEstimate.
  ///
  /// In en, this message translates to:
  /// **'Demo estimate: {count} units. Approve to run the demo.'**
  String chatEstimate(Object count);

  /// No description provided for @demoResultBalance.
  ///
  /// In en, this message translates to:
  /// **'{result}\nDemo balance: {count} units'**
  String demoResultBalance(Object result, Object count);

  /// No description provided for @forgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get forgotPassword;

  /// No description provided for @recoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Recover your account'**
  String get recoveryTitle;

  /// No description provided for @recoveryIntro.
  ///
  /// In en, this message translates to:
  /// **'Enter your account email to request a secure password reset link.'**
  String get recoveryIntro;

  /// No description provided for @sendRecoveryLink.
  ///
  /// In en, this message translates to:
  /// **'Send reset link'**
  String get sendRecoveryLink;

  /// No description provided for @recoveryRequested.
  ///
  /// In en, this message translates to:
  /// **'Your request was received. If this email has an account, a reset link will be sent. Check your spam folder too.'**
  String get recoveryRequested;

  /// No description provided for @resetPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get resetPasswordTitle;

  /// No description provided for @resetPasswordIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose a strong password. After resetting, sign in again on your devices.'**
  String get resetPasswordIntro;

  /// No description provided for @confirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get confirmPassword;

  /// No description provided for @passwordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get passwordMismatch;

  /// No description provided for @saveNewPassword.
  ///
  /// In en, this message translates to:
  /// **'Save new password'**
  String get saveNewPassword;

  /// No description provided for @passwordResetDone.
  ///
  /// In en, this message translates to:
  /// **'Your password was changed and previous sessions ended. Sign in with your new password.'**
  String get passwordResetDone;

  /// No description provided for @backToLogin.
  ///
  /// In en, this message translates to:
  /// **'Back to sign in'**
  String get backToLogin;

  /// No description provided for @recoveryUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Email delivery is currently unavailable. Try later or contact support.'**
  String get recoveryUnavailable;

  /// No description provided for @recoveryInvalidLink.
  ///
  /// In en, this message translates to:
  /// **'This link is invalid or expired. Request a new link.'**
  String get recoveryInvalidLink;

  /// No description provided for @recoveryRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Wait a moment and try again.'**
  String get recoveryRateLimited;

  /// No description provided for @recoverySignedOut.
  ///
  /// In en, this message translates to:
  /// **'Your session expired. Sign in again.'**
  String get recoverySignedOut;

  /// No description provided for @accountNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server. Check your connection and try again.'**
  String get accountNetworkError;

  /// No description provided for @verifyEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your email'**
  String get verifyEmailTitle;

  /// No description provided for @verifyEmailIntro.
  ///
  /// In en, this message translates to:
  /// **'Select Verify email to confirm ownership of the address linked to this request. Do not share this link.'**
  String get verifyEmailIntro;

  /// No description provided for @verifyEmailAction.
  ///
  /// In en, this message translates to:
  /// **'Verify email'**
  String get verifyEmailAction;

  /// No description provided for @emailVerifiedDone.
  ///
  /// In en, this message translates to:
  /// **'Your email is verified. Return to ChatFlex and refresh your account status.'**
  String get emailVerifiedDone;

  /// No description provided for @emailVerified.
  ///
  /// In en, this message translates to:
  /// **'Email verified'**
  String get emailVerified;

  /// No description provided for @emailUnverified.
  ///
  /// In en, this message translates to:
  /// **'Email not verified yet'**
  String get emailUnverified;

  /// No description provided for @sendVerification.
  ///
  /// In en, this message translates to:
  /// **'Send verification link'**
  String get sendVerification;

  /// No description provided for @verificationRequested.
  ///
  /// In en, this message translates to:
  /// **'Verification requested. Check your email, open the link and select Verify email.'**
  String get verificationRequested;

  /// No description provided for @refreshAccount.
  ///
  /// In en, this message translates to:
  /// **'Refresh account status'**
  String get refreshAccount;

  /// No description provided for @yourAccount.
  ///
  /// In en, this message translates to:
  /// **'Your account'**
  String get yourAccount;

  /// No description provided for @passwordMaxLength.
  ///
  /// In en, this message translates to:
  /// **'Use no more than 255 characters'**
  String get passwordMaxLength;

  /// No description provided for @accountInvalidDetails.
  ///
  /// In en, this message translates to:
  /// **'Check the entered details and try again.'**
  String get accountInvalidDetails;

  /// No description provided for @aiControls.
  ///
  /// In en, this message translates to:
  /// **'Assistant settings'**
  String get aiControls;

  /// No description provided for @aiControlsIntro.
  ///
  /// In en, this message translates to:
  /// **'Manage the trial provider and daily request limits. Changes apply to new requests; requests already running may finish.'**
  String get aiControlsIntro;

  /// No description provided for @aiSettingsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load assistant settings. Try again.'**
  String get aiSettingsLoadError;

  /// No description provided for @aiSettingsSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save settings. Check your connection and try again.'**
  String get aiSettingsSaveError;

  /// No description provided for @aiSettingsInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the model, limits and permission to activate the live provider.'**
  String get aiSettingsInvalid;

  /// No description provided for @aiSettingsConflict.
  ///
  /// In en, this message translates to:
  /// **'Settings changed in another session. Reload before saving.'**
  String get aiSettingsConflict;

  /// No description provided for @aiSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Assistant settings applied.'**
  String get aiSettingsSaved;

  /// No description provided for @aiStorageMissing.
  ///
  /// In en, this message translates to:
  /// **'Assistant settings are unavailable. Contact the server administrator.'**
  String get aiStorageMissing;

  /// No description provided for @providerLabel.
  ///
  /// In en, this message translates to:
  /// **'Provider for new requests'**
  String get providerLabel;

  /// No description provided for @mockProvider.
  ///
  /// In en, this message translates to:
  /// **'Local preview without a provider connection'**
  String get mockProvider;

  /// No description provided for @freeProvider.
  ///
  /// In en, this message translates to:
  /// **'OpenRouter — Free models only'**
  String get freeProvider;

  /// No description provided for @freeModelLabel.
  ///
  /// In en, this message translates to:
  /// **'Free OpenRouter model ID'**
  String get freeModelLabel;

  /// No description provided for @freeModelHelp.
  ///
  /// In en, this message translates to:
  /// **'Use openrouter/free or a model ID ending in :free.'**
  String get freeModelHelp;

  /// No description provided for @freeModelInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid free model ID.'**
  String get freeModelInvalid;

  /// No description provided for @maxOutputTokens.
  ///
  /// In en, this message translates to:
  /// **'Maximum output tokens per reply'**
  String get maxOutputTokens;

  /// No description provided for @platformDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'Platform requests per day'**
  String get platformDailyLimit;

  /// No description provided for @accountDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'Account requests per day'**
  String get accountDailyLimit;

  /// No description provided for @accountLimitTooHigh.
  ///
  /// In en, this message translates to:
  /// **'The account limit cannot exceed the platform limit.'**
  String get accountLimitTooHigh;

  /// No description provided for @saveAiSettings.
  ///
  /// In en, this message translates to:
  /// **'Save assistant settings'**
  String get saveAiSettings;

  /// No description provided for @reloadAiSettings.
  ///
  /// In en, this message translates to:
  /// **'Reload settings'**
  String get reloadAiSettings;

  /// No description provided for @confirmAiSettings.
  ///
  /// In en, this message translates to:
  /// **'Apply assistant settings?'**
  String get confirmAiSettings;

  /// No description provided for @applySettings.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get applySettings;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @liveDataNotice.
  ///
  /// In en, this message translates to:
  /// **'Activating a live provider sends user messages and limited conversation context to that provider.'**
  String get liveDataNotice;

  /// No description provided for @trialLimitsNote.
  ///
  /// In en, this message translates to:
  /// **'These are internal request limits, not a bill or a provider quota guarantee. New attempts count even if the provider fails; replaying a saved reply does not count again. Limits reset daily in UTC.'**
  String get trialLimitsNote;

  /// No description provided for @freeKeyReady.
  ///
  /// In en, this message translates to:
  /// **'OpenRouter key configured on the server'**
  String get freeKeyReady;

  /// No description provided for @freeKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'OpenRouter key needed on the server'**
  String get freeKeyMissing;

  /// No description provided for @activationAllowed.
  ///
  /// In en, this message translates to:
  /// **'Live provider activation allowed'**
  String get activationAllowed;

  /// No description provided for @activationBlocked.
  ///
  /// In en, this message translates to:
  /// **'Live activation requires server permission'**
  String get activationBlocked;

  /// No description provided for @mailReady.
  ///
  /// In en, this message translates to:
  /// **'Email configured for testing'**
  String get mailReady;

  /// No description provided for @mailMissing.
  ///
  /// In en, this message translates to:
  /// **'Email delivery is not configured yet'**
  String get mailMissing;

  /// No description provided for @keyPresenceNote.
  ///
  /// In en, this message translates to:
  /// **'Key status confirms presence only. A live test is needed to verify connectivity. Keys are managed on the server.'**
  String get keyPresenceNote;

  /// No description provided for @dailyTrialRequests.
  ///
  /// In en, this message translates to:
  /// **'Your requests today'**
  String get dailyTrialRequests;

  /// No description provided for @dailyTrialInactive.
  ///
  /// In en, this message translates to:
  /// **'Live daily request limits do not apply to the local preview.'**
  String get dailyTrialInactive;

  /// No description provided for @dailyTrialReached.
  ///
  /// In en, this message translates to:
  /// **'You used today\'s free messages. They reset at midnight UTC, or invite a friend for free messages, or subscribe.'**
  String get dailyTrialReached;

  /// No description provided for @platformTrialReached.
  ///
  /// In en, this message translates to:
  /// **'The platform reached its daily trial limit. Try again after midnight UTC.'**
  String get platformTrialReached;

  /// No description provided for @aiSettingsChanged.
  ///
  /// In en, this message translates to:
  /// **'Assistant settings changed. Retry the same message.'**
  String get aiSettingsChanged;

  /// No description provided for @integerRange.
  ///
  /// In en, this message translates to:
  /// **'Enter a number from {min} to {max}.'**
  String integerRange(Object min, Object max);

  /// No description provided for @activeAiProvider.
  ///
  /// In en, this message translates to:
  /// **'Current provider: {provider}'**
  String activeAiProvider(Object provider);

  /// No description provided for @dailyAttemptCount.
  ///
  /// In en, this message translates to:
  /// **'Attempts today: {used} of {limit}'**
  String dailyAttemptCount(Object used, Object limit);

  /// No description provided for @aiSettingsSummary.
  ///
  /// In en, this message translates to:
  /// **'Provider: {provider}\nFree model: {model}\nPlatform limit: {platform}\nAccount limit: {account}'**
  String aiSettingsSummary(
    Object provider,
    Object model,
    Object platform,
    Object account,
  );

  /// No description provided for @voiceReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · Tap the octopus and talk'**
  String get voiceReady;

  /// No description provided for @voiceStarting.
  ///
  /// In en, this message translates to:
  /// **'Getting the mic ready…'**
  String get voiceStarting;

  /// No description provided for @voiceReview.
  ///
  /// In en, this message translates to:
  /// **'Review your words, then send or start again'**
  String get voiceReview;

  /// No description provided for @voicePermissionError.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex needs microphone and speech recognition access to hear you. Turn them on in Settings and come back.'**
  String get voicePermissionError;

  /// No description provided for @voiceLanguageError.
  ///
  /// In en, this message translates to:
  /// **'This speech language is unavailable. Try another app language.'**
  String get voiceLanguageError;

  /// No description provided for @voiceDeliveryError.
  ///
  /// In en, this message translates to:
  /// **'Check chat for the request status and a safe retry. Nothing was resent automatically.'**
  String get voiceDeliveryError;

  /// No description provided for @voicePlaybackError.
  ///
  /// In en, this message translates to:
  /// **'The reply is saved in chat, but its audio could not play. Tap the octopus to try again.'**
  String get voicePlaybackError;

  /// No description provided for @voiceRecognitionError.
  ///
  /// In en, this message translates to:
  /// **'I couldn\'t hear you clearly. Tap the octopus and try again.'**
  String get voiceRecognitionError;

  /// No description provided for @voiceDeviceMode.
  ///
  /// In en, this message translates to:
  /// **'Voice conversation · Same chat and usage limits'**
  String get voiceDeviceMode;

  /// No description provided for @voiceStart.
  ///
  /// In en, this message translates to:
  /// **'Talk'**
  String get voiceStart;

  /// No description provided for @voiceFinish.
  ///
  /// In en, this message translates to:
  /// **'I\'m done'**
  String get voiceFinish;

  /// No description provided for @voiceInterrupt.
  ///
  /// In en, this message translates to:
  /// **'Interrupt'**
  String get voiceInterrupt;

  /// No description provided for @voiceDevicePrivacy.
  ///
  /// In en, this message translates to:
  /// **'The microphone is on only while voice mode is open. Your speech becomes text saved in this chat.'**
  String get voiceDevicePrivacy;

  /// No description provided for @teaching.
  ///
  /// In en, this message translates to:
  /// **'Dialect teaching'**
  String get teaching;

  /// No description provided for @teachingIntro.
  ///
  /// In en, this message translates to:
  /// **'Teach the assistant Libyan words and answer the questions it did not understand. Every answer becomes a lesson it uses from then on.'**
  String get teachingIntro;

  /// No description provided for @pendingQuestions.
  ///
  /// In en, this message translates to:
  /// **'Questions for you'**
  String get pendingQuestions;

  /// No description provided for @lessonsTab.
  ///
  /// In en, this message translates to:
  /// **'Lessons'**
  String get lessonsTab;

  /// No description provided for @noPendingQuestions.
  ///
  /// In en, this message translates to:
  /// **'No questions waiting. The assistant has understood everything so far.'**
  String get noPendingQuestions;

  /// No description provided for @customerAsked.
  ///
  /// In en, this message translates to:
  /// **'The customer wrote'**
  String get customerAsked;

  /// No description provided for @assistantReason.
  ///
  /// In en, this message translates to:
  /// **'Why it asked: {reason}'**
  String assistantReason(String reason);

  /// No description provided for @answerForAssistant.
  ///
  /// In en, this message translates to:
  /// **'What it means and how to answer'**
  String get answerForAssistant;

  /// No description provided for @lessonPhraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Word or phrase'**
  String get lessonPhraseLabel;

  /// No description provided for @replyToCustomer.
  ///
  /// In en, this message translates to:
  /// **'Also reply to the customer'**
  String get replyToCustomer;

  /// No description provided for @customerReplyLabel.
  ///
  /// In en, this message translates to:
  /// **'Reply the customer will see'**
  String get customerReplyLabel;

  /// No description provided for @customerReplyNote.
  ///
  /// In en, this message translates to:
  /// **'Sent as the assistant in the same conversation.'**
  String get customerReplyNote;

  /// No description provided for @saveAnswer.
  ///
  /// In en, this message translates to:
  /// **'Teach and close'**
  String get saveAnswer;

  /// No description provided for @dismissQuestion.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismissQuestion;

  /// No description provided for @answerSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved. The assistant uses this lesson from now on.'**
  String get answerSaved;

  /// No description provided for @questionClosed.
  ///
  /// In en, this message translates to:
  /// **'This question was already handled in another session.'**
  String get questionClosed;

  /// No description provided for @teachingLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load. Check the connection and try again.'**
  String get teachingLoadError;

  /// No description provided for @teachingSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save. Nothing was changed.'**
  String get teachingSaveError;

  /// No description provided for @teachingFieldRequired.
  ///
  /// In en, this message translates to:
  /// **'Write at least 2 characters.'**
  String get teachingFieldRequired;

  /// No description provided for @addLesson.
  ///
  /// In en, this message translates to:
  /// **'Add lesson'**
  String get addLesson;

  /// No description provided for @editLesson.
  ///
  /// In en, this message translates to:
  /// **'Edit lesson'**
  String get editLesson;

  /// No description provided for @lessonActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get lessonActive;

  /// No description provided for @lessonPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get lessonPaused;

  /// No description provided for @lessonFromQuestion.
  ///
  /// In en, this message translates to:
  /// **'From a customer question'**
  String get lessonFromQuestion;

  /// No description provided for @noLessons.
  ///
  /// In en, this message translates to:
  /// **'No lessons yet. Add the first Libyan word you want the assistant to understand.'**
  String get noLessons;

  /// No description provided for @saveLesson.
  ///
  /// In en, this message translates to:
  /// **'Save lesson'**
  String get saveLesson;

  /// No description provided for @teachingPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'Questions show only the customer\'s message, without their name or email.'**
  String get teachingPrivacyNote;

  /// No description provided for @myPlan.
  ///
  /// In en, this message translates to:
  /// **'Your plan'**
  String get myPlan;

  /// No description provided for @messagesLeft.
  ///
  /// In en, this message translates to:
  /// **'{count} messages left'**
  String messagesLeft(int count);

  /// No description provided for @planEnds.
  ///
  /// In en, this message translates to:
  /// **'Ends {date}'**
  String planEnds(String date);

  /// No description provided for @noActivePlan.
  ///
  /// In en, this message translates to:
  /// **'No active plan. Recharge with a card to start one.'**
  String get noActivePlan;

  /// No description provided for @rechargeCard.
  ///
  /// In en, this message translates to:
  /// **'Recharge with a card'**
  String get rechargeCard;

  /// No description provided for @cardNumber.
  ///
  /// In en, this message translates to:
  /// **'Card number (16 digits)'**
  String get cardNumber;

  /// No description provided for @cardInvalid.
  ///
  /// In en, this message translates to:
  /// **'This card number is not valid or was already used.'**
  String get cardInvalid;

  /// No description provided for @cardRedeemed.
  ///
  /// In en, this message translates to:
  /// **'Card applied. Your plan is active.'**
  String get cardRedeemed;

  /// No description provided for @redeemCard.
  ///
  /// In en, this message translates to:
  /// **'Apply card'**
  String get redeemCard;

  /// No description provided for @planRequired.
  ///
  /// In en, this message translates to:
  /// **'Your plan has run out. Recharge with a card from Usage to keep chatting.'**
  String get planRequired;

  /// No description provided for @rechargeError.
  ///
  /// In en, this message translates to:
  /// **'Could not recharge right now. Try again.'**
  String get rechargeError;

  /// No description provided for @adminPlansTitle.
  ///
  /// In en, this message translates to:
  /// **'Plans and recharge cards'**
  String get adminPlansTitle;

  /// No description provided for @plansIntro.
  ///
  /// In en, this message translates to:
  /// **'Prices are in Libyan dinar. A customer activates a plan with a recharge card, or you activate it after they pay.'**
  String get plansIntro;

  /// No description provided for @addPlan.
  ///
  /// In en, this message translates to:
  /// **'Add plan'**
  String get addPlan;

  /// No description provided for @editPlan.
  ///
  /// In en, this message translates to:
  /// **'Edit plan'**
  String get editPlan;

  /// No description provided for @planCode.
  ///
  /// In en, this message translates to:
  /// **'Code (lowercase English letters)'**
  String get planCode;

  /// No description provided for @planNameAr.
  ///
  /// In en, this message translates to:
  /// **'Arabic name'**
  String get planNameAr;

  /// No description provided for @planNameEn.
  ///
  /// In en, this message translates to:
  /// **'English name'**
  String get planNameEn;

  /// No description provided for @planPrice.
  ///
  /// In en, this message translates to:
  /// **'Price (LYD)'**
  String get planPrice;

  /// No description provided for @planDays.
  ///
  /// In en, this message translates to:
  /// **'Duration (days)'**
  String get planDays;

  /// No description provided for @planMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages included'**
  String get planMessages;

  /// No description provided for @planVisible.
  ///
  /// In en, this message translates to:
  /// **'Shown to customers'**
  String get planVisible;

  /// No description provided for @planHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden from customers'**
  String get planHidden;

  /// No description provided for @savePlan.
  ///
  /// In en, this message translates to:
  /// **'Save plan'**
  String get savePlan;

  /// No description provided for @planSummary.
  ///
  /// In en, this message translates to:
  /// **'{price} LYD · {days} days · {messages} messages'**
  String planSummary(String price, int days, int messages);

  /// No description provided for @noPlans.
  ///
  /// In en, this message translates to:
  /// **'No plans yet. Add the first one.'**
  String get noPlans;

  /// No description provided for @generateCards.
  ///
  /// In en, this message translates to:
  /// **'Generate cards'**
  String get generateCards;

  /// No description provided for @cardBatch.
  ///
  /// In en, this message translates to:
  /// **'Batch name, for example shop-tripoli-1'**
  String get cardBatch;

  /// No description provided for @cardCount.
  ///
  /// In en, this message translates to:
  /// **'Number of cards'**
  String get cardCount;

  /// No description provided for @cardsGenerated.
  ///
  /// In en, this message translates to:
  /// **'{count} cards generated. Copy them now; they will not be shown again.'**
  String cardsGenerated(int count);

  /// No description provided for @copyCards.
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get copyCards;

  /// No description provided for @cardsStatus.
  ///
  /// In en, this message translates to:
  /// **'{unused} unused · {redeemed} redeemed'**
  String cardsStatus(int unused, int redeemed);

  /// No description provided for @grantPlan.
  ///
  /// In en, this message translates to:
  /// **'Activate for a customer'**
  String get grantPlan;

  /// No description provided for @customerEmail.
  ///
  /// In en, this message translates to:
  /// **'Customer email'**
  String get customerEmail;

  /// No description provided for @paymentReference.
  ///
  /// In en, this message translates to:
  /// **'Payment reference, for example a Moamalat receipt'**
  String get paymentReference;

  /// No description provided for @grantDone.
  ///
  /// In en, this message translates to:
  /// **'Plan activated.'**
  String get grantDone;

  /// No description provided for @userNotFound.
  ///
  /// In en, this message translates to:
  /// **'No account uses this email.'**
  String get userNotFound;

  /// No description provided for @planField.
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get planField;

  /// No description provided for @priceInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a price like 15 or 7.5'**
  String get priceInvalid;

  /// No description provided for @codeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Use lowercase English letters, numbers, - or _'**
  String get codeInvalid;

  /// No description provided for @planSaved.
  ///
  /// In en, this message translates to:
  /// **'Plan saved.'**
  String get planSaved;

  /// No description provided for @deepseekProvider.
  ///
  /// In en, this message translates to:
  /// **'DeepSeek (paid, from the server)'**
  String get deepseekProvider;

  /// No description provided for @deepseekKeyReady.
  ///
  /// In en, this message translates to:
  /// **'DeepSeek key is set on the server'**
  String get deepseekKeyReady;

  /// No description provided for @deepseekKeyMissing.
  ///
  /// In en, this message translates to:
  /// **'DeepSeek key is not set on the server'**
  String get deepseekKeyMissing;

  /// No description provided for @voiceGreetingText.
  ///
  /// In en, this message translates to:
  /// **'Hi! How are you today? I\'m ChatFlex, your smart assistant. How can I help you today?'**
  String get voiceGreetingText;

  /// No description provided for @voiceGreetingStatus.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex says hello'**
  String get voiceGreetingStatus;

  /// No description provided for @voicePausedStatus.
  ///
  /// In en, this message translates to:
  /// **'Mic off · Tap the octopus to talk'**
  String get voicePausedStatus;

  /// No description provided for @voiceTapToInterrupt.
  ///
  /// In en, this message translates to:
  /// **'Tap the octopus to interrupt'**
  String get voiceTapToInterrupt;

  /// No description provided for @voiceTapToSend.
  ///
  /// In en, this message translates to:
  /// **'Tap the octopus when you\'re done'**
  String get voiceTapToSend;

  /// No description provided for @voiceMute.
  ///
  /// In en, this message translates to:
  /// **'Mute microphone'**
  String get voiceMute;

  /// No description provided for @voiceUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute microphone'**
  String get voiceUnmute;

  /// No description provided for @voiceOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get voiceOpenSettings;

  /// No description provided for @voiceYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get voiceYou;

  /// No description provided for @suggestionPlan.
  ///
  /// In en, this message translates to:
  /// **'Plan my day tomorrow'**
  String get suggestionPlan;

  /// No description provided for @suggestionWrite.
  ///
  /// In en, this message translates to:
  /// **'Write a formal message'**
  String get suggestionWrite;

  /// No description provided for @suggestionExplain.
  ///
  /// In en, this message translates to:
  /// **'Explain something simply'**
  String get suggestionExplain;

  /// No description provided for @suggestionIdeas.
  ///
  /// In en, this message translates to:
  /// **'Ideas for a small business'**
  String get suggestionIdeas;

  /// No description provided for @talkToChatFlex.
  ///
  /// In en, this message translates to:
  /// **'Talk to ChatFlex'**
  String get talkToChatFlex;

  /// No description provided for @styleSamplesTab.
  ///
  /// In en, this message translates to:
  /// **'From your chats'**
  String get styleSamplesTab;

  /// No description provided for @styleSamplesIntro.
  ///
  /// In en, this message translates to:
  /// **'When you chat with the assistant from this admin account, it keeps your messages as examples of how Libyans talk and imitates the style for everyone. Customers\' chats are never kept. Turn off any example you don\'t want used. In chat you can also write «تعلم: phrase = meaning» to teach a phrase, or «قاعدة: ...» to add a rule for every reply.'**
  String get styleSamplesIntro;

  /// No description provided for @noStyleSamples.
  ///
  /// In en, this message translates to:
  /// **'No examples yet. Chat with the assistant from your admin account and it will learn your way of speaking.'**
  String get noStyleSamples;

  /// No description provided for @lessonFromChat.
  ///
  /// In en, this message translates to:
  /// **'Taught in chat'**
  String get lessonFromChat;

  /// No description provided for @lessonIsRule.
  ///
  /// In en, this message translates to:
  /// **'Rule for every reply'**
  String get lessonIsRule;

  /// No description provided for @moodSad.
  ///
  /// In en, this message translates to:
  /// **'Sad'**
  String get moodSad;

  /// No description provided for @moodHappy.
  ///
  /// In en, this message translates to:
  /// **'Happy'**
  String get moodHappy;

  /// No description provided for @moodAngry.
  ///
  /// In en, this message translates to:
  /// **'Upset'**
  String get moodAngry;

  /// No description provided for @moodWorried.
  ///
  /// In en, this message translates to:
  /// **'Worried'**
  String get moodWorried;

  /// No description provided for @moodNeutral.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get moodNeutral;

  /// No description provided for @pronunciationTab.
  ///
  /// In en, this message translates to:
  /// **'Pronunciation'**
  String get pronunciationTab;

  /// No description provided for @pronunciationIntro.
  ///
  /// In en, this message translates to:
  /// **'Teach the voice how to say words in Libyan Arabic. Write the word as it appears in a reply and how it should sound (with tashkeel or Libyan spelling). The written reply in chat does not change.'**
  String get pronunciationIntro;

  /// No description provided for @addPronunciation.
  ///
  /// In en, this message translates to:
  /// **'Add word'**
  String get addPronunciation;

  /// No description provided for @editPronunciation.
  ///
  /// In en, this message translates to:
  /// **'Edit pronunciation'**
  String get editPronunciation;

  /// No description provided for @pronunciationPhraseLabel.
  ///
  /// In en, this message translates to:
  /// **'Word as written'**
  String get pronunciationPhraseLabel;

  /// No description provided for @pronunciationSpokenLabel.
  ///
  /// In en, this message translates to:
  /// **'How it sounds (e.g. شِنْ)'**
  String get pronunciationSpokenLabel;

  /// No description provided for @noPronunciations.
  ///
  /// In en, this message translates to:
  /// **'No words yet.'**
  String get noPronunciations;

  /// No description provided for @deletePronunciation.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deletePronunciation;

  /// No description provided for @pronunciationTestLabel.
  ///
  /// In en, this message translates to:
  /// **'Try a sentence'**
  String get pronunciationTestLabel;

  /// No description provided for @pronunciationTestButton.
  ///
  /// In en, this message translates to:
  /// **'Show how it is read'**
  String get pronunciationTestButton;

  /// No description provided for @pronunciationTestResult.
  ///
  /// In en, this message translates to:
  /// **'The voice will read it as: {spoken}'**
  String pronunciationTestResult(String spoken);

  /// No description provided for @pronunciationRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the word and how it sounds'**
  String get pronunciationRequired;

  /// No description provided for @voiceLimitTitle.
  ///
  /// In en, this message translates to:
  /// **'Free voice time is up'**
  String get voiceLimitTitle;

  /// No description provided for @voiceLimitReached.
  ///
  /// In en, this message translates to:
  /// **'Your voice time is used up. Subscribe or renew your plan to keep talking.'**
  String get voiceLimitReached;

  /// No description provided for @voiceSeePlans.
  ///
  /// In en, this message translates to:
  /// **'See plans'**
  String get voiceSeePlans;

  /// Banner on the voice call when the plan's premium voice minutes are used up and the phone's own voice is used.
  ///
  /// In en, this message translates to:
  /// **'Your plan\'s ChatFlex voice minutes are used up, so you\'re hearing your phone\'s voice for now. Tap to renew.'**
  String get voiceReducedNotice;

  /// No description provided for @subscribeTitle.
  ///
  /// In en, this message translates to:
  /// **'You\'ve used today\'s free messages'**
  String get subscribeTitle;

  /// No description provided for @subscribeBody.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to a plan to keep chatting now, or come back tomorrow for your free messages.'**
  String get subscribeBody;

  /// No description provided for @subscribeHowTo.
  ///
  /// In en, this message translates to:
  /// **'Buy a recharge card for the plan you want, then enter its number below.'**
  String get subscribeHowTo;

  /// No description provided for @planPriceLyd.
  ///
  /// In en, this message translates to:
  /// **'{price} LYD'**
  String planPriceLyd(String price);

  /// No description provided for @planAllowance.
  ///
  /// In en, this message translates to:
  /// **'{messages} messages · {minutes} voice min · {days} days'**
  String planAllowance(int messages, int minutes, int days);

  /// No description provided for @plansLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the plans. Try again.'**
  String get plansLoadError;

  /// No description provided for @exchangeRateTitle.
  ///
  /// In en, this message translates to:
  /// **'Dollar rate: {rate} LYD'**
  String exchangeRateTitle(String rate);

  /// No description provided for @exchangeRateUnset.
  ///
  /// In en, this message translates to:
  /// **'Dollar rate not set yet'**
  String get exchangeRateUnset;

  /// No description provided for @exchangeRateNote.
  ///
  /// In en, this message translates to:
  /// **'The rate is read from Telegram every minute. Plans with a dollar price follow it, so your profit in dollars stays the same.'**
  String get exchangeRateNote;

  /// No description provided for @changeRate.
  ///
  /// In en, this message translates to:
  /// **'Change rate'**
  String get changeRate;

  /// No description provided for @exchangeRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Dinars per US dollar (parallel market)'**
  String get exchangeRateLabel;

  /// No description provided for @rateInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a rate between 1 and 100, for example 11 or 11.25.'**
  String get rateInvalid;

  /// No description provided for @exchangeRateSaved.
  ///
  /// In en, this message translates to:
  /// **'Rate saved. {count} plans repriced.'**
  String exchangeRateSaved(int count);

  /// No description provided for @planUsdPrice.
  ///
  /// In en, this message translates to:
  /// **'Price in US dollars (optional)'**
  String get planUsdPrice;

  /// No description provided for @planUsdHint.
  ///
  /// In en, this message translates to:
  /// **'When set, the dinar price follows the dollar rate.'**
  String get planUsdHint;

  /// No description provided for @planUsdSuffix.
  ///
  /// In en, this message translates to:
  /// **'{summary} · \${usd}'**
  String planUsdSuffix(String summary, String usd);

  /// No description provided for @saveRate.
  ///
  /// In en, this message translates to:
  /// **'Save rate'**
  String get saveRate;

  /// No description provided for @rateSourceTelegram.
  ///
  /// In en, this message translates to:
  /// **'From Telegram @{channel} · market {market} + margin {margin}'**
  String rateSourceTelegram(String channel, String market, String margin);

  /// No description provided for @rateSourceManual.
  ///
  /// In en, this message translates to:
  /// **'Typed by hand · market {market} + margin {margin}'**
  String rateSourceManual(String market, String margin);

  /// No description provided for @refreshRate.
  ///
  /// In en, this message translates to:
  /// **'Refresh now'**
  String get refreshRate;

  /// No description provided for @changeMargin.
  ///
  /// In en, this message translates to:
  /// **'Margin'**
  String get changeMargin;

  /// No description provided for @marginLabel.
  ///
  /// In en, this message translates to:
  /// **'Dinars added on top of the market rate'**
  String get marginLabel;

  /// No description provided for @marginInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a margin between 0 and 5 dinars.'**
  String get marginInvalid;

  /// No description provided for @saveMargin.
  ///
  /// In en, this message translates to:
  /// **'Save margin'**
  String get saveMargin;

  /// No description provided for @wallet.
  ///
  /// In en, this message translates to:
  /// **'Wallet'**
  String get wallet;

  /// No description provided for @walletTitle.
  ///
  /// In en, this message translates to:
  /// **'Your wallet'**
  String get walletTitle;

  /// No description provided for @walletIntro.
  ///
  /// In en, this message translates to:
  /// **'Top up with a card from any shop and your plan starts right away.'**
  String get walletIntro;

  /// No description provided for @seePlans.
  ///
  /// In en, this message translates to:
  /// **'See plans and prices'**
  String get seePlans;

  /// No description provided for @payByCard.
  ///
  /// In en, this message translates to:
  /// **'Pay with a bank card'**
  String get payByCard;

  /// No description provided for @payByCardHint.
  ///
  /// In en, this message translates to:
  /// **'Moamalat · secure payment on the bank\'s page'**
  String get payByCardHint;

  /// No description provided for @choosePlan.
  ///
  /// In en, this message translates to:
  /// **'Choose a plan'**
  String get choosePlan;

  /// No description provided for @cardPaymentWaiting.
  ///
  /// In en, this message translates to:
  /// **'Checking the payment with the bank…'**
  String get cardPaymentWaiting;

  /// No description provided for @cardPaymentWaitingNote.
  ///
  /// In en, this message translates to:
  /// **'Finish paying on the page that opened, then come back here.'**
  String get cardPaymentWaitingNote;

  /// No description provided for @cardPaymentPaid.
  ///
  /// In en, this message translates to:
  /// **'Payment received and your plan is active.'**
  String get cardPaymentPaid;

  /// No description provided for @cardPaymentFailed.
  ///
  /// In en, this message translates to:
  /// **'The payment didn\'t go through and nothing was charged.'**
  String get cardPaymentFailed;

  /// No description provided for @cardPaymentReview.
  ///
  /// In en, this message translates to:
  /// **'This payment needs a review. If your card was charged, we\'ll check it and activate your plan.'**
  String get cardPaymentReview;

  /// No description provided for @cardPaymentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Card payment isn\'t available right now.'**
  String get cardPaymentUnavailable;

  /// No description provided for @orRechargeCard.
  ///
  /// In en, this message translates to:
  /// **'Have a recharge card?'**
  String get orRechargeCard;

  /// No description provided for @payByTransfer.
  ///
  /// In en, this message translates to:
  /// **'Pay by LYPay transfer'**
  String get payByTransfer;

  /// No description provided for @payByTransferHint.
  ///
  /// In en, this message translates to:
  /// **'Transfer from your bank app + receipt screenshot'**
  String get payByTransferHint;

  /// No description provided for @transferTitle.
  ///
  /// In en, this message translates to:
  /// **'Pay by transfer'**
  String get transferTitle;

  /// No description provided for @transferSteps.
  ///
  /// In en, this message translates to:
  /// **'1. Choose a plan.\n2. Transfer its price from your bank app to the account below.\n3. Upload the receipt and we\'ll activate your plan once we\'ve checked it.'**
  String get transferSteps;

  /// No description provided for @transferBank.
  ///
  /// In en, this message translates to:
  /// **'Bank'**
  String get transferBank;

  /// No description provided for @transferAccountName.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get transferAccountName;

  /// No description provided for @transferAccountNumber.
  ///
  /// In en, this message translates to:
  /// **'Account number'**
  String get transferAccountNumber;

  /// No description provided for @transferIban.
  ///
  /// In en, this message translates to:
  /// **'IBAN'**
  String get transferIban;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @attachReceipt.
  ///
  /// In en, this message translates to:
  /// **'Upload the receipt'**
  String get attachReceipt;

  /// No description provided for @changeReceipt.
  ///
  /// In en, this message translates to:
  /// **'Change picture'**
  String get changeReceipt;

  /// No description provided for @sendReceipt.
  ///
  /// In en, this message translates to:
  /// **'Send for review'**
  String get sendReceipt;

  /// No description provided for @transferSent.
  ///
  /// In en, this message translates to:
  /// **'We got your request ({reference}). We\'ll check the transfer and activate your plan.'**
  String transferSent(String reference);

  /// No description provided for @transferPending.
  ///
  /// In en, this message translates to:
  /// **'You have a transfer waiting for review ({reference}).'**
  String transferPending(String reference);

  /// No description provided for @transferRejected.
  ///
  /// In en, this message translates to:
  /// **'Your last transfer wasn\'t accepted: {reason}'**
  String transferRejected(String reason);

  /// No description provided for @transferApproved.
  ///
  /// In en, this message translates to:
  /// **'Your last transfer was accepted and your plan is active.'**
  String get transferApproved;

  /// No description provided for @transferInvalidReceipt.
  ///
  /// In en, this message translates to:
  /// **'Upload the receipt picture (JPG, PNG or WEBP, up to 10 MB).'**
  String get transferInvalidReceipt;

  /// No description provided for @transferError.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t send the request right now. Please try again.'**
  String get transferError;

  /// No description provided for @transferAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount to transfer'**
  String get transferAmount;

  /// No description provided for @dictate.
  ///
  /// In en, this message translates to:
  /// **'Speak to type'**
  String get dictate;

  /// No description provided for @stopDictation.
  ///
  /// In en, this message translates to:
  /// **'Stop dictation'**
  String get stopDictation;

  /// No description provided for @copyReply.
  ///
  /// In en, this message translates to:
  /// **'Copy reply'**
  String get copyReply;

  /// No description provided for @readAloud.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get readAloud;

  /// No description provided for @stopReading.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get stopReading;

  /// No description provided for @readAloudFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read this reply aloud on this device'**
  String get readAloudFailed;

  /// No description provided for @goodReply.
  ///
  /// In en, this message translates to:
  /// **'Good reply'**
  String get goodReply;

  /// No description provided for @badReply.
  ///
  /// In en, this message translates to:
  /// **'Bad reply'**
  String get badReply;

  /// No description provided for @badReplyThanks.
  ///
  /// In en, this message translates to:
  /// **'Thanks, we\'ll use this to improve the reply'**
  String get badReplyThanks;

  /// No description provided for @askAgain.
  ///
  /// In en, this message translates to:
  /// **'Ask again'**
  String get askAgain;

  /// No description provided for @personaChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get personaChat;

  /// No description provided for @personaTranslator.
  ///
  /// In en, this message translates to:
  /// **'Translator'**
  String get personaTranslator;

  /// No description provided for @personaTeacher.
  ///
  /// In en, this message translates to:
  /// **'Patient teacher'**
  String get personaTeacher;

  /// No description provided for @personaTrader.
  ///
  /// In en, this message translates to:
  /// **'Trader'**
  String get personaTrader;

  /// No description provided for @personaChatHint.
  ///
  /// In en, this message translates to:
  /// **'Your everyday helper'**
  String get personaChatHint;

  /// No description provided for @personaTranslatorHint.
  ///
  /// In en, this message translates to:
  /// **'Translates between Libyan Arabic and English'**
  String get personaTranslatorHint;

  /// No description provided for @personaTeacherHint.
  ///
  /// In en, this message translates to:
  /// **'Explains step by step and checks you got it'**
  String get personaTeacherHint;

  /// No description provided for @personaTraderHint.
  ///
  /// In en, this message translates to:
  /// **'Pricing in dinars, ads and customer replies'**
  String get personaTraderHint;

  /// No description provided for @personaTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a helper'**
  String get personaTitle;

  /// No description provided for @templatesTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready templates'**
  String get templatesTitle;

  /// No description provided for @personaAndTemplates.
  ///
  /// In en, this message translates to:
  /// **'Modes & templates'**
  String get personaAndTemplates;

  /// No description provided for @personaJoker.
  ///
  /// In en, this message translates to:
  /// **'Libyan joker'**
  String get personaJoker;

  /// No description provided for @personaJokerHint.
  ///
  /// In en, this message translates to:
  /// **'Helpful, with a Libyan sense of humor'**
  String get personaJokerHint;

  /// No description provided for @personaFormal.
  ///
  /// In en, this message translates to:
  /// **'Formal'**
  String get personaFormal;

  /// No description provided for @personaFormalHint.
  ///
  /// In en, this message translates to:
  /// **'Polite, tidy wording for work and paperwork'**
  String get personaFormalHint;

  /// No description provided for @personaSheikh.
  ///
  /// In en, this message translates to:
  /// **'Kind elder'**
  String get personaSheikh;

  /// No description provided for @personaSheikhHint.
  ///
  /// In en, this message translates to:
  /// **'Wisdom, Libyan proverbs and warm advice'**
  String get personaSheikhHint;

  /// No description provided for @personaPerChat.
  ///
  /// In en, this message translates to:
  /// **'Saved for this chat. Each chat can have its own personality.'**
  String get personaPerChat;

  /// No description provided for @trainConsentTitle.
  ///
  /// In en, this message translates to:
  /// **'Help Libo learn from my pictures'**
  String get trainConsentTitle;

  /// No description provided for @trainConsentHint.
  ///
  /// In en, this message translates to:
  /// **'Off unless you turn it on. You can stop at any time.'**
  String get trainConsentHint;

  /// No description provided for @trainConsentOn.
  ///
  /// In en, this message translates to:
  /// **'On. We have {count} of your pictures. Turn it off to delete them all.'**
  String trainConsentOn(int count);

  /// No description provided for @trainConsentAsk.
  ///
  /// In en, this message translates to:
  /// **'If you agree, we keep a copy of the pictures Libo draws for you in chat, with their description, so it learns to draw Libyan things better.\n\nWe never take photos you send, pictures with a clear face, or pictures you rated 👎. Names, numbers and emails are removed from the description.\n\nThe owner of ChatFlex reviews the pictures. They are uploaded privately to a training service and deleted from it after training.\n\nYou can stop at any time and we delete your pictures. A version that learned before you stopped cannot be made to forget.\n\nThis setting is for people aged 18 or over.'**
  String get trainConsentAsk;

  /// No description provided for @trainConsentAgree.
  ///
  /// In en, this message translates to:
  /// **'I am 18 or over and I agree'**
  String get trainConsentAgree;

  /// No description provided for @trainConsentStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped. Your pictures were deleted from training.'**
  String get trainConsentStopped;

  /// No description provided for @trainConsentError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the setting. Try again shortly.'**
  String get trainConsentError;

  /// No description provided for @memoryTitle.
  ///
  /// In en, this message translates to:
  /// **'My memory'**
  String get memoryTitle;

  /// No description provided for @memoryIntro.
  ///
  /// In en, this message translates to:
  /// **'When it is on, the octopus remembers what you tell it about yourself (city, tastes, family names, coming events) and asks about them later, like a friend. Everything shows here and you can edit or delete it.'**
  String get memoryIntro;

  /// No description provided for @memoryToggle.
  ///
  /// In en, this message translates to:
  /// **'Let the octopus remember me'**
  String get memoryToggle;

  /// No description provided for @memoryToggleHint.
  ///
  /// In en, this message translates to:
  /// **'Kept in your account only. Nobody else sees it.'**
  String get memoryToggleHint;

  /// No description provided for @memoryOff.
  ///
  /// In en, this message translates to:
  /// **'Memory is off: nothing new is saved and nothing below is used.'**
  String get memoryOff;

  /// No description provided for @memoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'It doesn\'t know anything about you yet. Tell it in a chat, or add something here.'**
  String get memoryEmpty;

  /// No description provided for @memoryAdd.
  ///
  /// In en, this message translates to:
  /// **'Add something'**
  String get memoryAdd;

  /// No description provided for @memoryAddHint.
  ///
  /// In en, this message translates to:
  /// **'For example: I live in Tripoli and take my coffee without sugar'**
  String get memoryAddHint;

  /// No description provided for @memoryEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get memoryEdit;

  /// No description provided for @memoryDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get memoryDelete;

  /// No description provided for @memoryClear.
  ///
  /// In en, this message translates to:
  /// **'Delete everything'**
  String get memoryClear;

  /// No description provided for @memoryClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete everything the octopus knows about you? This can\'t be undone.'**
  String get memoryClearConfirm;

  /// No description provided for @memoryWillAsk.
  ///
  /// In en, this message translates to:
  /// **'Will ask: {question}'**
  String memoryWillAsk(String question);

  /// No description provided for @memoryRemembered.
  ///
  /// In en, this message translates to:
  /// **'🧠 Remembered. You\'ll find it in «My memory»'**
  String get memoryRemembered;

  /// No description provided for @memoryLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your memory. Try again shortly.'**
  String get memoryLoadError;

  /// No description provided for @memoryInvite.
  ///
  /// In en, this message translates to:
  /// **'Want the octopus to remember you?'**
  String get memoryInvite;

  /// No description provided for @memoryCount.
  ///
  /// In en, this message translates to:
  /// **'{count} of {max}'**
  String memoryCount(int count, int max);

  /// No description provided for @recharge.
  ///
  /// In en, this message translates to:
  /// **'Recharge'**
  String get recharge;

  /// No description provided for @walletWithBalance.
  ///
  /// In en, this message translates to:
  /// **'Wallet · {count}'**
  String walletWithBalance(int count);

  /// No description provided for @balanceLow.
  ///
  /// In en, this message translates to:
  /// **'Only {count} messages left. Recharge to keep going.'**
  String balanceLow(int count);

  /// No description provided for @balanceEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your plan\'s messages ran out. Recharge to continue.'**
  String get balanceEmpty;

  /// No description provided for @paymentHistory.
  ///
  /// In en, this message translates to:
  /// **'Payment history'**
  String get paymentHistory;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No payments yet. Your first plan will show here.'**
  String get historyEmpty;

  /// No description provided for @historyByCard.
  ///
  /// In en, this message translates to:
  /// **'Bank card'**
  String get historyByCard;

  /// No description provided for @historyByTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer (LYPay)'**
  String get historyByTransfer;

  /// No description provided for @historyByRechargeCard.
  ///
  /// In en, this message translates to:
  /// **'Recharge card'**
  String get historyByRechargeCard;

  /// No description provided for @historyReferralGift.
  ///
  /// In en, this message translates to:
  /// **'Invite gift'**
  String get historyReferralGift;

  /// No description provided for @historyByOwner.
  ///
  /// In en, this message translates to:
  /// **'From ChatFlex'**
  String get historyByOwner;

  /// No description provided for @historyActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get historyActive;

  /// No description provided for @historyEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get historyEnded;

  /// No description provided for @historyPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get historyPending;

  /// No description provided for @historyRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get historyRejected;

  /// No description provided for @historyFailed.
  ///
  /// In en, this message translates to:
  /// **'Not completed'**
  String get historyFailed;

  /// No description provided for @historyFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get historyFree;

  /// No description provided for @inviteFriends.
  ///
  /// In en, this message translates to:
  /// **'Invite friends, get free messages'**
  String get inviteFriends;

  /// No description provided for @inviteIntro.
  ///
  /// In en, this message translates to:
  /// **'Send your code to a friend. When they buy their first plan, you both get {count} free messages.'**
  String inviteIntro(int count);

  /// No description provided for @yourInviteCode.
  ///
  /// In en, this message translates to:
  /// **'Your invite code'**
  String get yourInviteCode;

  /// No description provided for @inviteCopyMessage.
  ///
  /// In en, this message translates to:
  /// **'Copy invite message'**
  String get inviteCopyMessage;

  /// No description provided for @inviteShareText.
  ///
  /// In en, this message translates to:
  /// **'Try ChatFlex, the AI that speaks Libyan 🐙 Enter invite code {code} to get gift messages with your first plan.'**
  String inviteShareText(String code);

  /// No description provided for @inviteStats.
  ///
  /// In en, this message translates to:
  /// **'Friends joined: {invited} · Gifts earned: {rewarded}'**
  String inviteStats(int invited, int rewarded);

  /// No description provided for @inviteEnterTitle.
  ///
  /// In en, this message translates to:
  /// **'Got a code from a friend?'**
  String get inviteEnterTitle;

  /// No description provided for @inviteJoin.
  ///
  /// In en, this message translates to:
  /// **'Use code'**
  String get inviteJoin;

  /// No description provided for @inviteJoined.
  ///
  /// In en, this message translates to:
  /// **'Done! Free gift messages added 🎁 and your friend earns a share when you buy a plan.'**
  String get inviteJoined;

  /// No description provided for @inviteJoinedNote.
  ///
  /// In en, this message translates to:
  /// **'You joined with a friend\'s code and got free gift messages 🎁'**
  String get inviteJoinedNote;

  /// No description provided for @inviteCodeUnknown.
  ///
  /// In en, this message translates to:
  /// **'That code doesn\'t exist. Check it.'**
  String get inviteCodeUnknown;

  /// No description provided for @inviteCodeSelf.
  ///
  /// In en, this message translates to:
  /// **'You can\'t use your own code.'**
  String get inviteCodeSelf;

  /// No description provided for @inviteCodeClosed.
  ///
  /// In en, this message translates to:
  /// **'Codes can only be used on new accounts before the first plan.'**
  String get inviteCodeClosed;

  /// No description provided for @offlineQueued.
  ///
  /// In en, this message translates to:
  /// **'No internet. Your message is saved and will be sent when you\'re back online.'**
  String get offlineQueued;

  /// No description provided for @offlineNotice.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Saved chats can still be read.'**
  String get offlineNotice;

  /// No description provided for @conversationOptions.
  ///
  /// In en, this message translates to:
  /// **'Chat options'**
  String get conversationOptions;

  /// No description provided for @pinConversation.
  ///
  /// In en, this message translates to:
  /// **'Pin to top'**
  String get pinConversation;

  /// No description provided for @unpinConversation.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpinConversation;

  /// No description provided for @renameConversation.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get renameConversation;

  /// No description provided for @deleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteConversation;

  /// No description provided for @deleteConversationTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this chat?'**
  String get deleteConversationTitle;

  /// No description provided for @deleteConversationBody.
  ///
  /// In en, this message translates to:
  /// **'The chat will be removed from your list and can\'t be brought back.'**
  String get deleteConversationBody;

  /// No description provided for @saveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveTitle;

  /// No description provided for @appLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock with Face ID'**
  String get appLockTitle;

  /// No description provided for @appLockHint.
  ///
  /// In en, this message translates to:
  /// **'Chats open only with your face or phone passcode'**
  String get appLockHint;

  /// No description provided for @appLockReason.
  ///
  /// In en, this message translates to:
  /// **'Unlock ChatFlex'**
  String get appLockReason;

  /// No description provided for @appLocked.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex is locked'**
  String get appLocked;

  /// No description provided for @appUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get appUnlock;

  /// No description provided for @shareReply.
  ///
  /// In en, this message translates to:
  /// **'Share reply'**
  String get shareReply;

  /// No description provided for @shareAsImage.
  ///
  /// In en, this message translates to:
  /// **'Share as picture'**
  String get shareAsImage;

  /// No description provided for @shareAsText.
  ///
  /// In en, this message translates to:
  /// **'Share as text'**
  String get shareAsText;

  /// No description provided for @sharedFromChatFlex.
  ///
  /// In en, this message translates to:
  /// **'from ChatFlex'**
  String get sharedFromChatFlex;

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get takePhoto;

  /// No description provided for @choosePhoto.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo'**
  String get choosePhoto;

  /// No description provided for @photoForOctopus.
  ///
  /// In en, this message translates to:
  /// **'The octopus looks at it and answers'**
  String get photoForOctopus;

  /// No description provided for @photoReadyHint.
  ///
  /// In en, this message translates to:
  /// **'Ask about the photo, or just send it'**
  String get photoReadyHint;

  /// No description provided for @photoDefaultQuestion.
  ///
  /// In en, this message translates to:
  /// **'What do you see in this photo?'**
  String get photoDefaultQuestion;

  /// No description provided for @photoSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to send photos'**
  String get photoSignIn;

  /// No description provided for @photoFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t use that photo. Try another one (under 6 MB).'**
  String get photoFailed;

  /// No description provided for @photoUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Photos aren\'t available right now. Try later.'**
  String get photoUnavailable;

  /// No description provided for @liveCallMode.
  ///
  /// In en, this message translates to:
  /// **'Voice chat · Talk and interrupt any time'**
  String get liveCallMode;

  /// No description provided for @liveConnecting.
  ///
  /// In en, this message translates to:
  /// **'Getting ready…'**
  String get liveConnecting;

  /// No description provided for @liveListening.
  ///
  /// In en, this message translates to:
  /// **'Listening…'**
  String get liveListening;

  /// No description provided for @liveSpeaking.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex is talking'**
  String get liveSpeaking;

  /// No description provided for @liveMuted.
  ///
  /// In en, this message translates to:
  /// **'You\'re muted'**
  String get liveMuted;

  /// No description provided for @liveEnded.
  ///
  /// In en, this message translates to:
  /// **'Voice chat ended'**
  String get liveEnded;

  /// No description provided for @liveFailed.
  ///
  /// In en, this message translates to:
  /// **'Voice chat couldn\'t start. Try again in a moment.'**
  String get liveFailed;

  /// No description provided for @liveLimit.
  ///
  /// In en, this message translates to:
  /// **'Your voice minutes are used up.'**
  String get liveLimit;

  /// No description provided for @liveHangUp.
  ///
  /// In en, this message translates to:
  /// **'End voice chat'**
  String get liveHangUp;

  /// No description provided for @liveSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get liveSpeaker;

  /// No description provided for @voicePickTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick the octopus\'s voice'**
  String get voicePickTitle;

  /// No description provided for @voiceFemale.
  ///
  /// In en, this message translates to:
  /// **'Female voices'**
  String get voiceFemale;

  /// No description provided for @voiceMale.
  ///
  /// In en, this message translates to:
  /// **'Male voices'**
  String get voiceMale;

  /// No description provided for @voiceWarmFemale.
  ///
  /// In en, this message translates to:
  /// **'Warm'**
  String get voiceWarmFemale;

  /// No description provided for @voiceLightFemale.
  ///
  /// In en, this message translates to:
  /// **'Light and cheerful'**
  String get voiceLightFemale;

  /// No description provided for @voiceYoungFemale.
  ///
  /// In en, this message translates to:
  /// **'Youthful'**
  String get voiceYoungFemale;

  /// No description provided for @voiceCalmFemale.
  ///
  /// In en, this message translates to:
  /// **'Calm and confident'**
  String get voiceCalmFemale;

  /// No description provided for @voiceCheerfulMale.
  ///
  /// In en, this message translates to:
  /// **'Cheerful'**
  String get voiceCheerfulMale;

  /// No description provided for @voiceFriendlyMale.
  ///
  /// In en, this message translates to:
  /// **'Friendly'**
  String get voiceFriendlyMale;

  /// No description provided for @voiceSteadyMale.
  ///
  /// In en, this message translates to:
  /// **'Steady'**
  String get voiceSteadyMale;

  /// No description provided for @voiceCalmMale.
  ///
  /// In en, this message translates to:
  /// **'Calm'**
  String get voiceCalmMale;

  /// No description provided for @voiceChange.
  ///
  /// In en, this message translates to:
  /// **'Change voice'**
  String get voiceChange;

  /// No description provided for @levelTitle.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get levelTitle;

  /// No description provided for @levelSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pick how the octopus answers'**
  String get levelSubtitle;

  /// No description provided for @levelAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get levelAuto;

  /// No description provided for @levelAutoDetail.
  ///
  /// In en, this message translates to:
  /// **'Decides based on your question'**
  String get levelAutoDetail;

  /// No description provided for @levelFast.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get levelFast;

  /// No description provided for @levelFastDetail.
  ///
  /// In en, this message translates to:
  /// **'Short, instant answers'**
  String get levelFastDetail;

  /// No description provided for @levelSmart.
  ///
  /// In en, this message translates to:
  /// **'Smart'**
  String get levelSmart;

  /// No description provided for @levelSmartDetail.
  ///
  /// In en, this message translates to:
  /// **'Thinks deeper, structured answers · subscribers'**
  String get levelSmartDetail;

  /// No description provided for @levelSmartNeedsPlan.
  ///
  /// In en, this message translates to:
  /// **'\"Smart\" is for subscribers. Until then you get Auto.'**
  String get levelSmartNeedsPlan;

  /// No description provided for @plusCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get plusCamera;

  /// No description provided for @plusPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get plusPhotos;

  /// No description provided for @plusFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get plusFiles;

  /// No description provided for @plusPlugins.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get plusPlugins;

  /// No description provided for @guestAdvancedTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to try the advanced features'**
  String get guestAdvancedTitle;

  /// No description provided for @guestMoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Want more from the octopus? 🐙'**
  String get guestMoreTitle;

  /// No description provided for @guestMoreBody.
  ///
  /// In en, this message translates to:
  /// **'Smarter answers, upload files and photos, and more.'**
  String get guestMoreBody;

  /// No description provided for @guestSignUp.
  ///
  /// In en, this message translates to:
  /// **'Sign up for free'**
  String get guestSignUp;

  /// No description provided for @guestLogIn.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get guestLogIn;

  /// No description provided for @guestContinue.
  ///
  /// In en, this message translates to:
  /// **'Keep chatting without an account'**
  String get guestContinue;

  /// No description provided for @guestTryLater.
  ///
  /// In en, this message translates to:
  /// **'The octopus is busy, try again in a moment or sign in.'**
  String get guestTryLater;

  /// No description provided for @plusWebSearch.
  ///
  /// In en, this message translates to:
  /// **'Search the web'**
  String get plusWebSearch;

  /// No description provided for @plusWebSearchDetail.
  ///
  /// In en, this message translates to:
  /// **'Fresh info from Google, in the octopus\'s style'**
  String get plusWebSearchDetail;

  /// No description provided for @searchChip.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchChip;

  /// No description provided for @liveCameraOn.
  ///
  /// In en, this message translates to:
  /// **'Open camera'**
  String get liveCameraOn;

  /// No description provided for @liveCameraOff.
  ///
  /// In en, this message translates to:
  /// **'Close camera'**
  String get liveCameraOff;

  /// No description provided for @liveCameraFailed.
  ///
  /// In en, this message translates to:
  /// **'The camera couldn\'t open. Check the permission in Settings.'**
  String get liveCameraFailed;

  /// No description provided for @appLockSignOut.
  ///
  /// In en, this message translates to:
  /// **'Face ID not working? Sign out and sign in again'**
  String get appLockSignOut;

  /// No description provided for @inviteEarnIntro.
  ///
  /// In en, this message translates to:
  /// **'Send your code to friends. Each time one of them subscribes, you get {percent}% of it back in money, for {months} months.'**
  String inviteEarnIntro(String percent, int months);

  /// No description provided for @inviteEarned.
  ///
  /// In en, this message translates to:
  /// **'Earned from invites'**
  String get inviteEarned;

  /// No description provided for @inviteEarnedPending.
  ///
  /// In en, this message translates to:
  /// **'Paid out to you soon'**
  String get inviteEarnedPending;

  /// No description provided for @inviteEarningLine.
  ///
  /// In en, this message translates to:
  /// **'{payments} payments · until {until}'**
  String inviteEarningLine(int payments, String until);

  /// No description provided for @inviteNoEarnings.
  ///
  /// In en, this message translates to:
  /// **'No earnings yet. They show here as soon as a friend subscribes.'**
  String get inviteNoEarnings;

  /// No description provided for @inviteStatsPaid.
  ///
  /// In en, this message translates to:
  /// **'Friends joined: {invited} · Subscribed: {paid}'**
  String inviteStatsPaid(int invited, int paid);

  /// No description provided for @inviteShareEarn.
  ///
  /// In en, this message translates to:
  /// **'Try ChatFlex, the AI that speaks Libyan 🐙 Enter invite code {code} when you sign up.'**
  String inviteShareEarn(String code);

  /// No description provided for @documentDefaultQuestion.
  ///
  /// In en, this message translates to:
  /// **'Summarize this file and explain the key points.'**
  String get documentDefaultQuestion;

  /// No description provided for @documentInvalid.
  ///
  /// In en, this message translates to:
  /// **'The file must be a PDF, Word or text file under 10 MB.'**
  String get documentInvalid;

  /// No description provided for @documentReadyHint.
  ///
  /// In en, this message translates to:
  /// **'The octopus reads the file and answers about it'**
  String get documentReadyHint;

  /// No description provided for @removeFile.
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get removeFile;

  /// No description provided for @documentNoText.
  ///
  /// In en, this message translates to:
  /// **'I couldn\'t read text from this file. If it\'s a scan, send it as a photo.'**
  String get documentNoText;

  /// No description provided for @pluginsTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get pluginsTitle;

  /// No description provided for @pluginsIntro.
  ///
  /// In en, this message translates to:
  /// **'Connect ChatFlex to your tools and apps and use them from the chat.'**
  String get pluginsIntro;

  /// No description provided for @pluginsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get pluginsOn;

  /// No description provided for @pluginsSoon.
  ///
  /// In en, this message translates to:
  /// **'Soon'**
  String get pluginsSoon;

  /// No description provided for @pluginLibyaTools.
  ///
  /// In en, this message translates to:
  /// **'Libyan tools'**
  String get pluginLibyaTools;

  /// No description provided for @pluginLibyaToolsDetail.
  ///
  /// In en, this message translates to:
  /// **'Market dollar rate, prayer times and the weather in your city. Just ask: \"How much is the dollar?\"'**
  String get pluginLibyaToolsDetail;

  /// No description provided for @pluginGoogle.
  ///
  /// In en, this message translates to:
  /// **'Google Drive, Gmail and Calendar'**
  String get pluginGoogle;

  /// No description provided for @pluginGoogleDetail.
  ///
  /// In en, this message translates to:
  /// **'Reads your files and email, and adds events to your calendar.'**
  String get pluginGoogleDetail;

  /// No description provided for @pluginCanva.
  ///
  /// In en, this message translates to:
  /// **'Canva'**
  String get pluginCanva;

  /// No description provided for @pluginCanvaDetail.
  ///
  /// In en, this message translates to:
  /// **'Designs a post or an ad from the chat.'**
  String get pluginCanvaDetail;

  /// No description provided for @pluginMeta.
  ///
  /// In en, this message translates to:
  /// **'Facebook and Instagram'**
  String get pluginMeta;

  /// No description provided for @pluginMetaDetail.
  ///
  /// In en, this message translates to:
  /// **'Messenger and Instagram messages from your page, in one place.'**
  String get pluginMetaDetail;

  /// No description provided for @pluginWhatsapp.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp Business'**
  String get pluginWhatsapp;

  /// No description provided for @pluginWhatsappDetail.
  ///
  /// In en, this message translates to:
  /// **'Link your shop\'s number and talk to your customers from here.'**
  String get pluginWhatsappDetail;

  /// No description provided for @pluginDesktop.
  ///
  /// In en, this message translates to:
  /// **'ChatFlex for computers'**
  String get pluginDesktop;

  /// No description provided for @pluginDesktopDetail.
  ///
  /// In en, this message translates to:
  /// **'Windows and Mac app.'**
  String get pluginDesktopDetail;

  /// No description provided for @pluginMyAppsTitle.
  ///
  /// In en, this message translates to:
  /// **'Our apps'**
  String get pluginMyAppsTitle;

  /// No description provided for @pluginOtlop.
  ///
  /// In en, this message translates to:
  /// **'Otlop'**
  String get pluginOtlop;

  /// No description provided for @pluginOtlopDetail.
  ///
  /// In en, this message translates to:
  /// **'Order food or a delivery from the chat.'**
  String get pluginOtlopDetail;

  /// No description provided for @pluginTaxista.
  ///
  /// In en, this message translates to:
  /// **'Taxista'**
  String get pluginTaxista;

  /// No description provided for @pluginTaxistaDetail.
  ///
  /// In en, this message translates to:
  /// **'Order a taxi from the chat.'**
  String get pluginTaxistaDetail;

  /// No description provided for @pluginGoalMaster.
  ///
  /// In en, this message translates to:
  /// **'GoalMaster'**
  String get pluginGoalMaster;

  /// No description provided for @pluginGoalMasterDetail.
  ///
  /// In en, this message translates to:
  /// **'Book a pitch from the chat.'**
  String get pluginGoalMasterDetail;

  /// No description provided for @pluginFaceCar.
  ///
  /// In en, this message translates to:
  /// **'FaceCar'**
  String get pluginFaceCar;

  /// No description provided for @pluginFaceCarDetail.
  ///
  /// In en, this message translates to:
  /// **'Find a car or list yours from the chat.'**
  String get pluginFaceCarDetail;

  /// No description provided for @pluginLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get pluginLink;

  /// No description provided for @pluginUnlink.
  ///
  /// In en, this message translates to:
  /// **'Unlink'**
  String get pluginUnlink;

  /// No description provided for @pluginLinked.
  ///
  /// In en, this message translates to:
  /// **'Linked'**
  String get pluginLinked;

  /// No description provided for @pluginLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Agree on the page that opens, then come back to ChatFlex.'**
  String get pluginLinkHint;

  /// No description provided for @offerConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get offerConfirm;

  /// No description provided for @offerTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get offerTotal;

  /// No description provided for @offerOrdered.
  ///
  /// In en, this message translates to:
  /// **'Ordered ✅'**
  String get offerOrdered;

  /// No description provided for @offerFailed.
  ///
  /// In en, this message translates to:
  /// **'This offer expired or the app refused it. Ask again.'**
  String get offerFailed;

  /// No description provided for @liveScreenOn.
  ///
  /// In en, this message translates to:
  /// **'Share screen'**
  String get liveScreenOn;

  /// No description provided for @liveScreenOff.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing the screen'**
  String get liveScreenOff;

  /// No description provided for @liveScreenHint.
  ///
  /// In en, this message translates to:
  /// **'Pick ChatFlex and tap \"Start Broadcast\". The octopus sees your screen and keeps talking with you even outside the app.'**
  String get liveScreenHint;

  /// No description provided for @offerFrom.
  ///
  /// In en, this message translates to:
  /// **'From: {place}'**
  String offerFrom(String place);

  /// No description provided for @offerTo.
  ///
  /// In en, this message translates to:
  /// **'To: {place}'**
  String offerTo(String place);

  /// No description provided for @offerOpenRide.
  ///
  /// In en, this message translates to:
  /// **'Open ride, on the meter'**
  String get offerOpenRide;

  /// No description provided for @offerByMeter.
  ///
  /// In en, this message translates to:
  /// **'On the meter'**
  String get offerByMeter;

  /// No description provided for @offerMeter.
  ///
  /// In en, this message translates to:
  /// **'Opening fare {opening}, then {perKm} per km'**
  String offerMeter(String opening, String perKm);

  /// No description provided for @offerRideType.
  ///
  /// In en, this message translates to:
  /// **'Ride type'**
  String get offerRideType;

  /// No description provided for @offerSaveAsk.
  ///
  /// In en, this message translates to:
  /// **'Save this place?'**
  String get offerSaveAsk;

  /// No description provided for @offerSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get offerSave;

  /// No description provided for @offerNo.
  ///
  /// In en, this message translates to:
  /// **'No, thanks'**
  String get offerNo;

  /// No description provided for @offerSaveName.
  ///
  /// In en, this message translates to:
  /// **'What should we call it?'**
  String get offerSaveName;

  /// No description provided for @offerSaveHint.
  ///
  /// In en, this message translates to:
  /// **'For example: Home, Work'**
  String get offerSaveHint;

  /// No description provided for @offerSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved ✅ Next time just say its name.'**
  String get offerSaved;

  /// No description provided for @offerSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save it.'**
  String get offerSaveFailed;

  /// No description provided for @offerStatus.
  ///
  /// In en, this message translates to:
  /// **'Status: {status}'**
  String offerStatus(String status);

  /// No description provided for @offerRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get offerRefresh;

  /// No description provided for @offerCancelOrder.
  ///
  /// In en, this message translates to:
  /// **'Cancel order'**
  String get offerCancelOrder;

  /// No description provided for @offerCancelAsk.
  ///
  /// In en, this message translates to:
  /// **'Cancel this order?'**
  String get offerCancelAsk;

  /// No description provided for @offerCancelYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, cancel'**
  String get offerCancelYes;

  /// No description provided for @offerCancelled.
  ///
  /// In en, this message translates to:
  /// **'Order cancelled'**
  String get offerCancelled;

  /// No description provided for @offerExpired.
  ///
  /// In en, this message translates to:
  /// **'This offer expired. Ask again for a fresh price.'**
  String get offerExpired;

  /// No description provided for @offerDone.
  ///
  /// In en, this message translates to:
  /// **'Done ✅'**
  String get offerDone;

  /// No description provided for @offerHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get offerHome;

  /// No description provided for @offerWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get offerWork;

  /// No description provided for @offerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get offerCancel;

  /// No description provided for @replyFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'I couldn\'t answer just now. Tap retry and I\'ll answer.'**
  String get replyFailedRetry;

  /// No description provided for @waOpenInbox.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get waOpenInbox;

  /// No description provided for @waLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Link WhatsApp'**
  String get waLinkTitle;

  /// No description provided for @waLinkIntro.
  ///
  /// In en, this message translates to:
  /// **'Use a number that is not open in the WhatsApp app on any phone. Meta sends a code to it by SMS or call.'**
  String get waLinkIntro;

  /// No description provided for @waCoexistTitle.
  ///
  /// In en, this message translates to:
  /// **'Number in WhatsApp Business? Keep it working in both'**
  String get waCoexistTitle;

  /// No description provided for @waCoexistDetail.
  ///
  /// In en, this message translates to:
  /// **'Your number keeps working in the WhatsApp Business app on your phone, and the shop assistant answers customers with you. Just scan Meta\'s code in the app, no SMS code needed.'**
  String get waCoexistDetail;

  /// No description provided for @waCoexistButton.
  ///
  /// In en, this message translates to:
  /// **'Link my WhatsApp Business number'**
  String get waCoexistButton;

  /// No description provided for @waCoexistHint.
  ///
  /// In en, this message translates to:
  /// **'Finish on Meta\'s page, then come back to ChatFlex.'**
  String get waCoexistHint;

  /// No description provided for @waNewNumberTitle.
  ///
  /// In en, this message translates to:
  /// **'Or link a new number without WhatsApp'**
  String get waNewNumberTitle;

  /// No description provided for @waCountryCode.
  ///
  /// In en, this message translates to:
  /// **'Country code'**
  String get waCountryCode;

  /// No description provided for @waNumber.
  ///
  /// In en, this message translates to:
  /// **'Number'**
  String get waNumber;

  /// No description provided for @waBusinessName.
  ///
  /// In en, this message translates to:
  /// **'Business name (as customers will see it)'**
  String get waBusinessName;

  /// No description provided for @waBySms.
  ///
  /// In en, this message translates to:
  /// **'Code by SMS'**
  String get waBySms;

  /// No description provided for @waByCall.
  ///
  /// In en, this message translates to:
  /// **'Code by call'**
  String get waByCall;

  /// No description provided for @waSendCode.
  ///
  /// In en, this message translates to:
  /// **'Send the code'**
  String get waSendCode;

  /// No description provided for @waCode.
  ///
  /// In en, this message translates to:
  /// **'The 6-digit code'**
  String get waCode;

  /// No description provided for @waActivate.
  ///
  /// In en, this message translates to:
  /// **'Activate'**
  String get waActivate;

  /// No description provided for @waLinked.
  ///
  /// In en, this message translates to:
  /// **'Your number is linked ✅'**
  String get waLinked;

  /// No description provided for @waInboxTitle.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp chats'**
  String get waInboxTitle;

  /// No description provided for @waInboxEmpty.
  ///
  /// In en, this message translates to:
  /// **'No messages yet. When a customer writes to your number it shows here.'**
  String get waInboxEmpty;

  /// No description provided for @waWindowClosed.
  ///
  /// In en, this message translates to:
  /// **'Free reply closed (24h passed)'**
  String get waWindowClosed;

  /// No description provided for @waMessageHint.
  ///
  /// In en, this message translates to:
  /// **'Write a reply…'**
  String get waMessageHint;

  /// No description provided for @waSuggest.
  ///
  /// In en, this message translates to:
  /// **'Suggest a reply'**
  String get waSuggest;

  /// No description provided for @waSuggestNote.
  ///
  /// In en, this message translates to:
  /// **'Check the suggestion and fill in anything in [brackets] before you send.'**
  String get waSuggestNote;

  /// No description provided for @waRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording… tap to send'**
  String get waRecording;

  /// No description provided for @waTemplate.
  ///
  /// In en, this message translates to:
  /// **'Send a template (paid from your balance)'**
  String get waTemplate;

  /// No description provided for @waTemplateName.
  ///
  /// In en, this message translates to:
  /// **'Template name'**
  String get waTemplateName;

  /// No description provided for @waTemplateParams.
  ///
  /// In en, this message translates to:
  /// **'Values, one per line'**
  String get waTemplateParams;

  /// No description provided for @waSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get waSend;

  /// No description provided for @waError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get waError;

  /// No description provided for @metaMessenger.
  ///
  /// In en, this message translates to:
  /// **'Messenger'**
  String get metaMessenger;

  /// No description provided for @metaInstagram.
  ///
  /// In en, this message translates to:
  /// **'Instagram'**
  String get metaInstagram;

  /// No description provided for @waitingForNetwork.
  ///
  /// In en, this message translates to:
  /// **'Weak connection… your message is saved and goes out by itself.'**
  String get waitingForNetwork;

  /// No description provided for @searchInChats.
  ///
  /// In en, this message translates to:
  /// **'Search chats'**
  String get searchInChats;

  /// No description provided for @noSearchResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get noSearchResults;

  /// No description provided for @devicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Signed-in devices'**
  String get devicesTitle;

  /// No description provided for @devicesHint.
  ///
  /// In en, this message translates to:
  /// **'See where you\'re signed in'**
  String get devicesHint;

  /// No description provided for @thisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get thisDevice;

  /// No description provided for @signOutDevice.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOutDevice;

  /// No description provided for @signOutOtherDevices.
  ///
  /// In en, this message translates to:
  /// **'Sign out of all other devices'**
  String get signOutOtherDevices;

  /// No description provided for @devicesLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load devices. Pull to try again.'**
  String get devicesLoadError;

  /// No description provided for @paymentMethodsHint.
  ///
  /// In en, this message translates to:
  /// **'Recharge cards, Moamalat, LYPay'**
  String get paymentMethodsHint;

  /// No description provided for @usagePlanHint.
  ///
  /// In en, this message translates to:
  /// **'Messages left and your plan'**
  String get usagePlanHint;

  /// No description provided for @accountSection.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountSection;

  /// No description provided for @settingsHint.
  ///
  /// In en, this message translates to:
  /// **'Language, look, Face ID'**
  String get settingsHint;

  /// No description provided for @inviteGiftIntro.
  ///
  /// In en, this message translates to:
  /// **'Every friend who joins with your code and starts chatting gives you {inviter} free messages, and they get {friend} as a gift.'**
  String inviteGiftIntro(int inviter, int friend);

  /// No description provided for @inviteBonusLeft.
  ///
  /// In en, this message translates to:
  /// **'Your extra free messages'**
  String get inviteBonusLeft;

  /// No description provided for @inviteBonusStats.
  ///
  /// In en, this message translates to:
  /// **'Friends who chatted: {friends} · Messages earned: {messages}'**
  String inviteBonusStats(int friends, int messages);

  /// No description provided for @inviteBonusNote.
  ///
  /// In en, this message translates to:
  /// **'Used after your free daily messages run out. They never expire.'**
  String get inviteBonusNote;

  /// No description provided for @inviteShare.
  ///
  /// In en, this message translates to:
  /// **'Send the invite'**
  String get inviteShare;

  /// No description provided for @inviteShareLink.
  ///
  /// In en, this message translates to:
  /// **'Try ChatFlex, the AI that speaks Libyan 🐙 Join from this link and get {friend} free messages: {link}\nInvite code: {code}'**
  String inviteShareLink(int friend, String link, String code);

  /// No description provided for @inviteWelcomeGift.
  ///
  /// In en, this message translates to:
  /// **'You joined with a friend\'s invite 🎁 Free gift messages added.'**
  String get inviteWelcomeGift;

  /// No description provided for @inviteForFreeMessages.
  ///
  /// In en, this message translates to:
  /// **'Not paying? Invite a friend for free messages 🎁'**
  String get inviteForFreeMessages;

  /// No description provided for @dailyBonusCount.
  ///
  /// In en, this message translates to:
  /// **'Plus {count} extra free messages from invites'**
  String dailyBonusCount(int count);

  /// No description provided for @shopTitle.
  ///
  /// In en, this message translates to:
  /// **'Shop assistant'**
  String get shopTitle;

  /// No description provided for @shopIntro.
  ///
  /// In en, this message translates to:
  /// **'Teach the assistant about your shop and it answers your customers on WhatsApp, Messenger and Instagram. Each reply uses one message from your plan.'**
  String get shopIntro;

  /// No description provided for @shopAutoReply.
  ///
  /// In en, this message translates to:
  /// **'Auto-reply to customers'**
  String get shopAutoReply;

  /// No description provided for @shopAutoReplyHint.
  ///
  /// In en, this message translates to:
  /// **'When a customer needs you, the assistant pauses and notifies you. When you reply yourself it stays quiet for two hours.'**
  String get shopAutoReplyHint;

  /// No description provided for @shopInfo.
  ///
  /// In en, this message translates to:
  /// **'Shop info'**
  String get shopInfo;

  /// No description provided for @shopName.
  ///
  /// In en, this message translates to:
  /// **'Shop name'**
  String get shopName;

  /// No description provided for @shopAbout.
  ///
  /// In en, this message translates to:
  /// **'What do you sell? (short)'**
  String get shopAbout;

  /// No description provided for @shopHours.
  ///
  /// In en, this message translates to:
  /// **'Opening hours'**
  String get shopHours;

  /// No description provided for @shopAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get shopAddress;

  /// No description provided for @shopDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery and its price'**
  String get shopDelivery;

  /// No description provided for @shopPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment methods'**
  String get shopPayment;

  /// No description provided for @shopGreeting.
  ///
  /// In en, this message translates to:
  /// **'Welcome message (optional)'**
  String get shopGreeting;

  /// No description provided for @shopNotes.
  ///
  /// In en, this message translates to:
  /// **'Other notes for the assistant'**
  String get shopNotes;

  /// No description provided for @shopSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get shopSave;

  /// No description provided for @shopSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved ✅'**
  String get shopSaved;

  /// No description provided for @shopProducts.
  ///
  /// In en, this message translates to:
  /// **'Products and prices'**
  String get shopProducts;

  /// No description provided for @shopAddProduct.
  ///
  /// In en, this message translates to:
  /// **'Add product'**
  String get shopAddProduct;

  /// No description provided for @shopProductName.
  ///
  /// In en, this message translates to:
  /// **'Product name'**
  String get shopProductName;

  /// No description provided for @shopPrice.
  ///
  /// In en, this message translates to:
  /// **'Price (LYD)'**
  String get shopPrice;

  /// No description provided for @shopProductDetail.
  ///
  /// In en, this message translates to:
  /// **'Details (optional)'**
  String get shopProductDetail;

  /// No description provided for @shopAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get shopAvailable;

  /// No description provided for @shopFaqs.
  ///
  /// In en, this message translates to:
  /// **'Customer questions'**
  String get shopFaqs;

  /// No description provided for @shopAddFaq.
  ///
  /// In en, this message translates to:
  /// **'Add question'**
  String get shopAddFaq;

  /// No description provided for @shopQuestion.
  ///
  /// In en, this message translates to:
  /// **'Question'**
  String get shopQuestion;

  /// No description provided for @shopAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get shopAnswer;

  /// No description provided for @shopDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get shopDelete;

  /// No description provided for @shopTry.
  ///
  /// In en, this message translates to:
  /// **'Try the assistant'**
  String get shopTry;

  /// No description provided for @shopTryHint.
  ///
  /// In en, this message translates to:
  /// **'Ask something as a customer…'**
  String get shopTryHint;

  /// No description provided for @shopTryHandoff.
  ///
  /// In en, this message translates to:
  /// **'Here the assistant would hand the customer to you.'**
  String get shopTryHandoff;

  /// No description provided for @shopBotOn.
  ///
  /// In en, this message translates to:
  /// **'Assistant on'**
  String get shopBotOn;

  /// No description provided for @shopBotPaused.
  ///
  /// In en, this message translates to:
  /// **'Assistant paused'**
  String get shopBotPaused;

  /// No description provided for @shopBotOff.
  ///
  /// In en, this message translates to:
  /// **'Assistant off for this customer'**
  String get shopBotOff;

  /// No description provided for @shopNeedsHuman.
  ///
  /// In en, this message translates to:
  /// **'Needs you'**
  String get shopNeedsHuman;

  /// No description provided for @shopBotResume.
  ///
  /// In en, this message translates to:
  /// **'Resume assistant'**
  String get shopBotResume;

  /// No description provided for @shopBotStop.
  ///
  /// In en, this message translates to:
  /// **'Stop assistant'**
  String get shopBotStop;

  /// No description provided for @shopByBot.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get shopByBot;

  /// No description provided for @shopOpen.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get shopOpen;

  /// No description provided for @feedbackTab.
  ///
  /// In en, this message translates to:
  /// **'Customer ratings'**
  String get feedbackTab;

  /// No description provided for @feedbackIntro.
  ///
  /// In en, this message translates to:
  /// **'Approve good replies and write the right reply for bad ones. Only what you approve is used to train Libo.'**
  String get feedbackIntro;

  /// No description provided for @feedbackPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you'**
  String get feedbackPending;

  /// No description provided for @feedbackApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get feedbackApproved;

  /// No description provided for @feedbackRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get feedbackRejected;

  /// No description provided for @noFeedback.
  ///
  /// In en, this message translates to:
  /// **'No ratings here.'**
  String get noFeedback;

  /// No description provided for @feedbackCustomerAsked.
  ///
  /// In en, this message translates to:
  /// **'Customer wrote'**
  String get feedbackCustomerAsked;

  /// No description provided for @feedbackAssistantSaid.
  ///
  /// In en, this message translates to:
  /// **'Assistant replied'**
  String get feedbackAssistantSaid;

  /// No description provided for @feedbackCustomerNote.
  ///
  /// In en, this message translates to:
  /// **'Customer note: {note}'**
  String feedbackCustomerNote(String note);

  /// No description provided for @feedbackIdealLabel.
  ///
  /// In en, this message translates to:
  /// **'The right reply (needed for 👎)'**
  String get feedbackIdealLabel;

  /// No description provided for @feedbackApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve for Libo'**
  String get feedbackApprove;

  /// No description provided for @feedbackReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get feedbackReject;

  /// No description provided for @feedbackUndo.
  ///
  /// In en, this message translates to:
  /// **'Back to review'**
  String get feedbackUndo;

  /// No description provided for @feedbackNeedsIdeal.
  ///
  /// In en, this message translates to:
  /// **'Write the right reply before approving a 👎.'**
  String get feedbackNeedsIdeal;

  /// No description provided for @feedbackDownloadSft.
  ///
  /// In en, this message translates to:
  /// **'Download training examples'**
  String get feedbackDownloadSft;

  /// No description provided for @feedbackDownloadPreference.
  ///
  /// In en, this message translates to:
  /// **'Download better/worse pairs'**
  String get feedbackDownloadPreference;

  /// No description provided for @feedbackDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded {count} examples.'**
  String feedbackDownloaded(int count);

  /// No description provided for @badReplyNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'What should the reply have been?'**
  String get badReplyNoteTitle;

  /// No description provided for @badReplyNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Write the reply you expected, or what was wrong (optional)'**
  String get badReplyNoteHint;

  /// No description provided for @badReplyNoteSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get badReplyNoteSend;

  /// No description provided for @badReplyNoteSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get badReplyNoteSkip;

  /// No description provided for @translateChip.
  ///
  /// In en, this message translates to:
  /// **'Interpreter'**
  String get translateChip;

  /// No description provided for @translateTitle.
  ///
  /// In en, this message translates to:
  /// **'Live interpreter'**
  String get translateTitle;

  /// No description provided for @translatePickTitle.
  ///
  /// In en, this message translates to:
  /// **'Translate with which language?'**
  String get translatePickTitle;

  /// No description provided for @translatePickHint.
  ///
  /// In en, this message translates to:
  /// **'Speak Libyan and the octopus says it to the other person in their language, then translates their reply back. Put the phone between you.'**
  String get translatePickHint;

  /// No description provided for @translateMode.
  ///
  /// In en, this message translates to:
  /// **'Live interpreter · Libyan ⇄ {language}'**
  String translateMode(String language);

  /// No description provided for @translateExit.
  ///
  /// In en, this message translates to:
  /// **'Back to normal voice chat'**
  String get translateExit;

  /// No description provided for @translateChange.
  ///
  /// In en, this message translates to:
  /// **'Change language'**
  String get translateChange;

  /// No description provided for @translateListening.
  ///
  /// In en, this message translates to:
  /// **'Listening… either of you can talk'**
  String get translateListening;

  /// No description provided for @translateSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Translating…'**
  String get translateSpeaking;

  /// No description provided for @snapTitle.
  ///
  /// In en, this message translates to:
  /// **'Snap & understand'**
  String get snapTitle;

  /// No description provided for @snapMenuDetail.
  ///
  /// In en, this message translates to:
  /// **'Invoice, medicine, car fault, menu… snap it and we explain'**
  String get snapMenuDetail;

  /// No description provided for @snapIntro.
  ///
  /// In en, this message translates to:
  /// **'Pick what you\'re snapping; we read the text and tell you what matters.'**
  String get snapIntro;

  /// No description provided for @snapAny.
  ///
  /// In en, this message translates to:
  /// **'Anything'**
  String get snapAny;

  /// No description provided for @snapInvoice.
  ///
  /// In en, this message translates to:
  /// **'Invoice'**
  String get snapInvoice;

  /// No description provided for @snapMedicine.
  ///
  /// In en, this message translates to:
  /// **'Medicine'**
  String get snapMedicine;

  /// No description provided for @snapCar.
  ///
  /// In en, this message translates to:
  /// **'Car'**
  String get snapCar;

  /// No description provided for @snapMenu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get snapMenu;

  /// No description provided for @snapPaper.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get snapPaper;

  /// No description provided for @snapTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get snapTakePhoto;

  /// No description provided for @snapFromPhotos.
  ///
  /// In en, this message translates to:
  /// **'Choose from photos'**
  String get snapFromPhotos;

  /// No description provided for @snapReadyHint.
  ///
  /// In en, this message translates to:
  /// **'{kind}: ask something specific, or just send it'**
  String snapReadyHint(String kind);

  /// No description provided for @snapAnyQuestion.
  ///
  /// In en, this message translates to:
  /// **'What is this? Explain what matters'**
  String get snapAnyQuestion;

  /// No description provided for @snapInvoiceQuestion.
  ///
  /// In en, this message translates to:
  /// **'Check this invoice: items, total, and any mistakes?'**
  String get snapInvoiceQuestion;

  /// No description provided for @snapMedicineQuestion.
  ///
  /// In en, this message translates to:
  /// **'What is this medicine for, and what are the warnings?'**
  String get snapMedicineQuestion;

  /// No description provided for @snapCarQuestion.
  ///
  /// In en, this message translates to:
  /// **'What does this mean on my car? Can I keep driving?'**
  String get snapCarQuestion;

  /// No description provided for @snapMenuQuestion.
  ///
  /// In en, this message translates to:
  /// **'What should I order from this menu?'**
  String get snapMenuQuestion;

  /// No description provided for @snapPaperQuestion.
  ///
  /// In en, this message translates to:
  /// **'Summarise this paper. What do I need to do?'**
  String get snapPaperQuestion;

  /// No description provided for @storiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Kids\' stories'**
  String get storiesTitle;

  /// No description provided for @storiesIntro.
  ///
  /// In en, this message translates to:
  /// **'A brand-new story every time, read aloud in a warm Libyan voice, starring your child by name.'**
  String get storiesIntro;

  /// No description provided for @storiesChildName.
  ///
  /// In en, this message translates to:
  /// **'Child\'s name'**
  String get storiesChildName;

  /// No description provided for @storiesAge.
  ///
  /// In en, this message translates to:
  /// **'Age'**
  String get storiesAge;

  /// No description provided for @storiesAgeSmall.
  ///
  /// In en, this message translates to:
  /// **'3 to 5'**
  String get storiesAgeSmall;

  /// No description provided for @storiesAgeMiddle.
  ///
  /// In en, this message translates to:
  /// **'6 to 8'**
  String get storiesAgeMiddle;

  /// No description provided for @storiesAgeBig.
  ///
  /// In en, this message translates to:
  /// **'9 to 12'**
  String get storiesAgeBig;

  /// No description provided for @storiesTheme.
  ///
  /// In en, this message translates to:
  /// **'What is it about?'**
  String get storiesTheme;

  /// No description provided for @storyThemeSleep.
  ///
  /// In en, this message translates to:
  /// **'Bedtime'**
  String get storyThemeSleep;

  /// No description provided for @storyThemeCourage.
  ///
  /// In en, this message translates to:
  /// **'Courage'**
  String get storyThemeCourage;

  /// No description provided for @storyThemeHonesty.
  ///
  /// In en, this message translates to:
  /// **'Honesty'**
  String get storyThemeHonesty;

  /// No description provided for @storyThemeSharing.
  ///
  /// In en, this message translates to:
  /// **'Sharing'**
  String get storyThemeSharing;

  /// No description provided for @storyThemeClean.
  ///
  /// In en, this message translates to:
  /// **'Keeping clean'**
  String get storyThemeClean;

  /// No description provided for @storyThemeSpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get storyThemeSpace;

  /// No description provided for @storyThemeSea.
  ///
  /// In en, this message translates to:
  /// **'The sea'**
  String get storyThemeSea;

  /// No description provided for @storyThemeDesert.
  ///
  /// In en, this message translates to:
  /// **'The desert'**
  String get storyThemeDesert;

  /// No description provided for @storyThemeAnimals.
  ///
  /// In en, this message translates to:
  /// **'Animals'**
  String get storyThemeAnimals;

  /// No description provided for @storiesLesson.
  ///
  /// In en, this message translates to:
  /// **'Something to learn (optional)'**
  String get storiesLesson;

  /// No description provided for @storiesTell.
  ///
  /// In en, this message translates to:
  /// **'Tell the story'**
  String get storiesTell;

  /// No description provided for @storiesWriting.
  ///
  /// In en, this message translates to:
  /// **'The octopus is writing the story…'**
  String get storiesWriting;

  /// No description provided for @storiesListen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get storiesListen;

  /// No description provided for @storiesStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get storiesStop;

  /// No description provided for @storiesAnother.
  ///
  /// In en, this message translates to:
  /// **'New story'**
  String get storiesAnother;

  /// No description provided for @storiesNameMissing.
  ///
  /// In en, this message translates to:
  /// **'Type the child\'s name first'**
  String get storiesNameMissing;

  /// No description provided for @storiesFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t write the story right now. Try again shortly.'**
  String get storiesFailed;

  /// No description provided for @storiesPhoneVoice.
  ///
  /// In en, this message translates to:
  /// **'The natural voice isn\'t available right now, so the phone\'s voice will read it.'**
  String get storiesPhoneVoice;

  /// No description provided for @storiesConversationTitle.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s story'**
  String storiesConversationTitle(String name);

  /// No description provided for @marketTitle.
  ///
  /// In en, this message translates to:
  /// **'Today\'s market'**
  String get marketTitle;

  /// No description provided for @marketSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Dollar, gold and fuel, with an alert when a price hits your number'**
  String get marketSubtitle;

  /// No description provided for @marketDollar.
  ///
  /// In en, this message translates to:
  /// **'Dollar (parallel market)'**
  String get marketDollar;

  /// No description provided for @marketCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get marketCash;

  /// No description provided for @marketBank.
  ///
  /// In en, this message translates to:
  /// **'Cheques'**
  String get marketBank;

  /// No description provided for @marketPerDollar.
  ///
  /// In en, this message translates to:
  /// **'LYD per dollar'**
  String get marketPerDollar;

  /// No description provided for @marketWeek.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get marketWeek;

  /// No description provided for @marketGold.
  ///
  /// In en, this message translates to:
  /// **'Gold (per gram)'**
  String get marketGold;

  /// No description provided for @marketKarat.
  ///
  /// In en, this message translates to:
  /// **'{karat}K'**
  String marketKarat(String karat);

  /// No description provided for @marketGoldNote.
  ///
  /// In en, this message translates to:
  /// **'Approximate, from the world price (\${ounce}/oz) and the dollar rate, without workmanship'**
  String marketGoldNote(String ounce);

  /// No description provided for @marketFuel.
  ///
  /// In en, this message translates to:
  /// **'Fuel'**
  String get marketFuel;

  /// No description provided for @marketFuelNote.
  ///
  /// In en, this message translates to:
  /// **'State price at Brega stations'**
  String get marketFuelNote;

  /// No description provided for @marketPerUnit.
  ///
  /// In en, this message translates to:
  /// **'LYD / {unit}'**
  String marketPerUnit(String unit);

  /// No description provided for @marketUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String marketUpdated(String time);

  /// No description provided for @marketUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not available now'**
  String get marketUnavailable;

  /// No description provided for @marketLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load prices. Pull down to try again.'**
  String get marketLoadFailed;

  /// No description provided for @marketAlerts.
  ///
  /// In en, this message translates to:
  /// **'My alerts'**
  String get marketAlerts;

  /// No description provided for @marketAlertsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Set an alert and get a notification when a price reaches your number.'**
  String get marketAlertsEmpty;

  /// No description provided for @marketAlertsSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to set alerts.'**
  String get marketAlertsSignIn;

  /// No description provided for @marketAddAlert.
  ///
  /// In en, this message translates to:
  /// **'New alert'**
  String get marketAddAlert;

  /// No description provided for @marketAlertItem.
  ///
  /// In en, this message translates to:
  /// **'For what?'**
  String get marketAlertItem;

  /// No description provided for @marketAlertThreshold.
  ///
  /// In en, this message translates to:
  /// **'Tell me when it reaches'**
  String get marketAlertThreshold;

  /// No description provided for @marketAlertNow.
  ///
  /// In en, this message translates to:
  /// **'Now: {price}'**
  String marketAlertNow(String price);

  /// No description provided for @marketAlertSave.
  ///
  /// In en, this message translates to:
  /// **'Set alert'**
  String get marketAlertSave;

  /// No description provided for @marketAlertAbove.
  ///
  /// In en, this message translates to:
  /// **'When it rises to {price}'**
  String marketAlertAbove(String price);

  /// No description provided for @marketAlertBelow.
  ///
  /// In en, this message translates to:
  /// **'When it falls to {price}'**
  String marketAlertBelow(String price);

  /// No description provided for @marketAlertFired.
  ///
  /// In en, this message translates to:
  /// **'Reached {price} ✓'**
  String marketAlertFired(String price);

  /// No description provided for @marketAlertRearm.
  ///
  /// In en, this message translates to:
  /// **'Turn on again'**
  String get marketAlertRearm;

  /// No description provided for @marketAlertDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get marketAlertDelete;

  /// No description provided for @marketAlertSame.
  ///
  /// In en, this message translates to:
  /// **'That\'s today\'s price; pick a higher or lower number.'**
  String get marketAlertSame;

  /// No description provided for @marketAlertTooMany.
  ///
  /// In en, this message translates to:
  /// **'You have the maximum of 10 alerts. Delete one first.'**
  String get marketAlertTooMany;

  /// No description provided for @marketAlertInvalid.
  ///
  /// In en, this message translates to:
  /// **'Type a valid number, e.g. 11.5'**
  String get marketAlertInvalid;

  /// No description provided for @marketAlertFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the alert, try again.'**
  String get marketAlertFailed;

  /// No description provided for @marketItemUsd.
  ///
  /// In en, this message translates to:
  /// **'Dollar'**
  String get marketItemUsd;

  /// No description provided for @marketItemGold.
  ///
  /// In en, this message translates to:
  /// **'Gold {karat}K'**
  String marketItemGold(String karat);

  /// No description provided for @marketAskChat.
  ///
  /// In en, this message translates to:
  /// **'Ask the octopus about the market'**
  String get marketAskChat;

  /// No description provided for @editMessage.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get editMessage;

  /// No description provided for @copyMessage.
  ///
  /// In en, this message translates to:
  /// **'Copy message'**
  String get copyMessage;

  /// No description provided for @stopReply.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopReply;

  /// No description provided for @replyStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped. Edit your message or send a new one.'**
  String get replyStopped;

  /// No description provided for @liveDriveChip.
  ///
  /// In en, this message translates to:
  /// **'In the car'**
  String get liveDriveChip;

  /// No description provided for @liveDriveTooltip.
  ///
  /// In en, this message translates to:
  /// **'While you drive: short answers, nothing to read'**
  String get liveDriveTooltip;

  /// No description provided for @liveDriveMode.
  ///
  /// In en, this message translates to:
  /// **'In the car · hands-free'**
  String get liveDriveMode;

  /// No description provided for @liveTaskSayYes.
  ///
  /// In en, this message translates to:
  /// **'Say «yes» to confirm'**
  String get liveTaskSayYes;

  /// No description provided for @liveScreenHintAndroid.
  ///
  /// In en, this message translates to:
  /// **'Tap \"Start\" in Android\'s message. The octopus sees your screen and keeps talking with you even outside the app.'**
  String get liveScreenHintAndroid;

  /// No description provided for @liveAskLook.
  ///
  /// In en, this message translates to:
  /// **'What\'s this?'**
  String get liveAskLook;

  /// No description provided for @liveAskRead.
  ///
  /// In en, this message translates to:
  /// **'Read it'**
  String get liveAskRead;

  /// No description provided for @liveAskTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get liveAskTranslate;

  /// No description provided for @liveAskGuide.
  ///
  /// In en, this message translates to:
  /// **'Step by step'**
  String get liveAskGuide;

  /// No description provided for @deleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get deleteAccount;

  /// No description provided for @deleteAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account for good?'**
  String get deleteAccountTitle;

  /// No description provided for @deleteAccountBody.
  ///
  /// In en, this message translates to:
  /// **'Your account and all your chats, photos, memory, balance and plans will be deleted. This can\'t be undone. Type DELETE to confirm.'**
  String get deleteAccountBody;

  /// No description provided for @deleteAccountType.
  ///
  /// In en, this message translates to:
  /// **'Type: DELETE'**
  String get deleteAccountType;

  /// No description provided for @deleteAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete for good'**
  String get deleteAccountConfirm;

  /// No description provided for @deleteAccountDone.
  ///
  /// In en, this message translates to:
  /// **'Your account and all its data were deleted.'**
  String get deleteAccountDone;

  /// No description provided for @deleteAccountError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete the account right now. Try again.'**
  String get deleteAccountError;

  /// No description provided for @offlineModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Offline mode'**
  String get offlineModeTitle;

  /// No description provided for @offlineModeHint.
  ///
  /// In en, this message translates to:
  /// **'A small Libo on your phone answers when the internet drops'**
  String get offlineModeHint;

  /// No description provided for @offlineSmall.
  ///
  /// In en, this message translates to:
  /// **'Small and fast'**
  String get offlineSmall;

  /// No description provided for @offlineSmallHint.
  ///
  /// In en, this message translates to:
  /// **'{size} GB, downloads by itself on Wi-Fi'**
  String offlineSmallHint(String size);

  /// No description provided for @offlineLarge.
  ///
  /// In en, this message translates to:
  /// **'Stronger and smarter'**
  String get offlineLarge;

  /// No description provided for @offlineLargeHint.
  ///
  /// In en, this message translates to:
  /// **'{size} GB, better answers, uses more battery'**
  String offlineLargeHint(String size);

  /// No description provided for @offlineLargeUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Needs a newer phone'**
  String get offlineLargeUnsupported;

  /// No description provided for @offlineDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading… {percent}%'**
  String offlineDownloading(String percent);

  /// No description provided for @offlineReady.
  ///
  /// In en, this message translates to:
  /// **'Ready. If the internet drops, Libo answers from your phone.'**
  String get offlineReady;

  /// No description provided for @offlineWaitingWifi.
  ///
  /// In en, this message translates to:
  /// **'Downloads by itself as soon as you\'re on Wi-Fi.'**
  String get offlineWaitingWifi;

  /// No description provided for @offlineDownloadNow.
  ///
  /// In en, this message translates to:
  /// **'Download now'**
  String get offlineDownloadNow;

  /// No description provided for @offlineFailed.
  ///
  /// In en, this message translates to:
  /// **'The download didn\'t finish.'**
  String get offlineFailed;

  /// No description provided for @offlineUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Your phone doesn\'t have enough memory for offline mode.'**
  String get offlineUnsupported;

  /// No description provided for @offlineOff.
  ///
  /// In en, this message translates to:
  /// **'Off. Turn it on so Libo can answer without internet.'**
  String get offlineOff;

  /// No description provided for @offlineTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off and free the space'**
  String get offlineTurnOff;

  /// No description provided for @offlineTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get offlineTurnOn;

  /// No description provided for @offlineReplyBadge.
  ///
  /// In en, this message translates to:
  /// **'Offline reply'**
  String get offlineReplyBadge;

  /// No description provided for @offlineAnswerOnline.
  ///
  /// In en, this message translates to:
  /// **'Answer online'**
  String get offlineAnswerOnline;

  /// No description provided for @offlineBanner.
  ///
  /// In en, this message translates to:
  /// **'No internet: Libo is answering from your phone.'**
  String get offlineBanner;

  /// No description provided for @offlineSynced.
  ///
  /// In en, this message translates to:
  /// **'Offline replies were saved to your account.'**
  String get offlineSynced;

  /// No description provided for @liveEyesChip.
  ///
  /// In en, this message translates to:
  /// **'Octopus eyes'**
  String get liveEyesChip;

  /// No description provided for @liveEyesTooltip.
  ///
  /// In en, this message translates to:
  /// **'The octopus watches through the camera and speaks up when it sees something for you'**
  String get liveEyesTooltip;

  /// No description provided for @memoryRemindAt.
  ///
  /// In en, this message translates to:
  /// **'⏰ Reminds you: {when}'**
  String memoryRemindAt(String when);

  /// No description provided for @memoryRemindYearly.
  ///
  /// In en, this message translates to:
  /// **'⏰ Reminds you every year: {when}'**
  String memoryRemindYearly(String when);

  /// No description provided for @deepThink.
  ///
  /// In en, this message translates to:
  /// **'Deep thinking'**
  String get deepThink;

  /// No description provided for @deepThinkOn.
  ///
  /// In en, this message translates to:
  /// **'Deep thinking is on: it thinks longer and shows its steps.'**
  String get deepThinkOn;

  /// No description provided for @deepThinkOff.
  ///
  /// In en, this message translates to:
  /// **'Deep thinking is off.'**
  String get deepThinkOff;

  /// No description provided for @deepThinkLimit.
  ///
  /// In en, this message translates to:
  /// **'You used today\'s free deep thinking. It\'s unlimited with a plan.'**
  String get deepThinkLimit;

  /// No description provided for @thinkingLive.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get thinkingLive;

  /// No description provided for @thoughtFor.
  ///
  /// In en, this message translates to:
  /// **'Thought for {seconds}s'**
  String thoughtFor(int seconds);

  /// No description provided for @thoughtSteps.
  ///
  /// In en, this message translates to:
  /// **'Thinking steps'**
  String get thoughtSteps;

  /// No description provided for @chartBar.
  ///
  /// In en, this message translates to:
  /// **'Bars'**
  String get chartBar;

  /// No description provided for @chartLine.
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get chartLine;

  /// No description provided for @chartPie.
  ///
  /// In en, this message translates to:
  /// **'Pie'**
  String get chartPie;

  /// No description provided for @chartDrawing.
  ///
  /// In en, this message translates to:
  /// **'Drawing a chart…'**
  String get chartDrawing;

  /// No description provided for @copyTable.
  ///
  /// In en, this message translates to:
  /// **'Copy table'**
  String get copyTable;

  /// No description provided for @tableCopied.
  ///
  /// In en, this message translates to:
  /// **'Table copied'**
  String get tableCopied;

  /// No description provided for @moreOptions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get moreOptions;

  /// No description provided for @shareChat.
  ///
  /// In en, this message translates to:
  /// **'Share chat'**
  String get shareChat;

  /// No description provided for @shareChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Share this chat'**
  String get shareChatTitle;

  /// No description provided for @shareChatBody.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can read this chat up to now and continue it in their own ChatFlex. New messages stay private until you share again.'**
  String get shareChatBody;

  /// No description provided for @shareChatSend.
  ///
  /// In en, this message translates to:
  /// **'Send the link'**
  String get shareChatSend;

  /// No description provided for @shareChatCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get shareChatCopy;

  /// No description provided for @shareChatCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get shareChatCopied;

  /// No description provided for @shareChatStop.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing'**
  String get shareChatStop;

  /// No description provided for @shareChatStopped.
  ///
  /// In en, this message translates to:
  /// **'Sharing stopped: the link no longer opens.'**
  String get shareChatStopped;

  /// No description provided for @shareChatFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t make the link now. Try again.'**
  String get shareChatFailed;

  /// No description provided for @sharedChatOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening your friend\'s chat…'**
  String get sharedChatOpening;

  /// No description provided for @sharedChatOpened.
  ///
  /// In en, this message translates to:
  /// **'Your friend\'s chat is here: continue it!'**
  String get sharedChatOpened;

  /// No description provided for @sharedChatGone.
  ///
  /// In en, this message translates to:
  /// **'This link was stopped or doesn\'t exist.'**
  String get sharedChatGone;

  /// No description provided for @myOctopus.
  ///
  /// In en, this message translates to:
  /// **'My character'**
  String get myOctopus;

  /// No description provided for @myOctopusIntro.
  ///
  /// In en, this message translates to:
  /// **'Pick who it is: the octopus, a cat, anime, a cartoon person or a Libyan character. Then dress it and name it. It sits in the middle of the top bar and reacts while you talk.'**
  String get myOctopusIntro;

  /// No description provided for @octopusName.
  ///
  /// In en, this message translates to:
  /// **'Its name'**
  String get octopusName;

  /// No description provided for @octopusNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Bobo'**
  String get octopusNameHint;

  /// No description provided for @octopusStyleTitle.
  ///
  /// In en, this message translates to:
  /// **'Octopus extras'**
  String get octopusStyleTitle;

  /// No description provided for @octopusSkinTitle.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get octopusSkinTitle;

  /// No description provided for @octopusOutfitTitle.
  ///
  /// In en, this message translates to:
  /// **'Clothes'**
  String get octopusOutfitTitle;

  /// No description provided for @octopusHatTitle.
  ///
  /// In en, this message translates to:
  /// **'On its head'**
  String get octopusHatTitle;

  /// No description provided for @octopusGlassesTitle.
  ///
  /// In en, this message translates to:
  /// **'Glasses'**
  String get octopusGlassesTitle;

  /// No description provided for @octopusBubble.
  ///
  /// In en, this message translates to:
  /// **'Show in the middle of the top bar'**
  String get octopusBubble;

  /// No description provided for @octopusBubbleHint.
  ///
  /// In en, this message translates to:
  /// **'Always there and reacts while you chat. Tap it for options.'**
  String get octopusBubbleHint;

  /// No description provided for @octopusSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get octopusSave;

  /// No description provided for @octopusSaved.
  ///
  /// In en, this message translates to:
  /// **'Your character is ready ✨'**
  String get octopusSaved;

  /// No description provided for @octopusSaveError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save it. Try again.'**
  String get octopusSaveError;

  /// No description provided for @octopusRandom.
  ///
  /// In en, this message translates to:
  /// **'Surprise me'**
  String get octopusRandom;

  /// No description provided for @octopusHide.
  ///
  /// In en, this message translates to:
  /// **'Hide it'**
  String get octopusHide;

  /// No description provided for @octopusTalk.
  ///
  /// In en, this message translates to:
  /// **'Talk to me'**
  String get octopusTalk;

  /// No description provided for @octopusDress.
  ///
  /// In en, this message translates to:
  /// **'Change my look'**
  String get octopusDress;

  /// No description provided for @octopusHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden. Bring it back from «My character».'**
  String get octopusHidden;

  /// No description provided for @octopusOptNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get octopusOptNone;

  /// No description provided for @octopusOptClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get octopusOptClassic;

  /// No description provided for @octopusOptKitten.
  ///
  /// In en, this message translates to:
  /// **'Kitten'**
  String get octopusOptKitten;

  /// No description provided for @octopusOptBunny.
  ///
  /// In en, this message translates to:
  /// **'Bunny'**
  String get octopusOptBunny;

  /// No description provided for @octopusOptRobot.
  ///
  /// In en, this message translates to:
  /// **'Robot'**
  String get octopusOptRobot;

  /// No description provided for @octopusOptAlien.
  ///
  /// In en, this message translates to:
  /// **'Alien'**
  String get octopusOptAlien;

  /// No description provided for @octopusOptNinja.
  ///
  /// In en, this message translates to:
  /// **'Ninja'**
  String get octopusOptNinja;

  /// No description provided for @octopusOptOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get octopusOptOrange;

  /// No description provided for @octopusOptPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get octopusOptPink;

  /// No description provided for @octopusOptPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get octopusOptPurple;

  /// No description provided for @octopusOptBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get octopusOptBlue;

  /// No description provided for @octopusOptGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get octopusOptGreen;

  /// No description provided for @octopusOptGold.
  ///
  /// In en, this message translates to:
  /// **'Gold'**
  String get octopusOptGold;

  /// No description provided for @octopusOptRed.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get octopusOptRed;

  /// No description provided for @octopusOptMint.
  ///
  /// In en, this message translates to:
  /// **'Mint'**
  String get octopusOptMint;

  /// No description provided for @octopusOptBowtie.
  ///
  /// In en, this message translates to:
  /// **'Bow tie'**
  String get octopusOptBowtie;

  /// No description provided for @octopusOptSuit.
  ///
  /// In en, this message translates to:
  /// **'Suit & tie'**
  String get octopusOptSuit;

  /// No description provided for @octopusOptJersey.
  ///
  /// In en, this message translates to:
  /// **'Libya scarf'**
  String get octopusOptJersey;

  /// No description provided for @octopusOptFarmla.
  ///
  /// In en, this message translates to:
  /// **'Farmla vest'**
  String get octopusOptFarmla;

  /// No description provided for @octopusOptScarf.
  ///
  /// In en, this message translates to:
  /// **'Winter scarf'**
  String get octopusOptScarf;

  /// No description provided for @octopusOptHoodie.
  ///
  /// In en, this message translates to:
  /// **'Hoodie'**
  String get octopusOptHoodie;

  /// No description provided for @octopusOptChechia.
  ///
  /// In en, this message translates to:
  /// **'Chechia'**
  String get octopusOptChechia;

  /// No description provided for @octopusOptCap.
  ///
  /// In en, this message translates to:
  /// **'Cap'**
  String get octopusOptCap;

  /// No description provided for @octopusOptCrown.
  ///
  /// In en, this message translates to:
  /// **'Crown'**
  String get octopusOptCrown;

  /// No description provided for @octopusOptHeadphones.
  ///
  /// In en, this message translates to:
  /// **'Headphones'**
  String get octopusOptHeadphones;

  /// No description provided for @octopusOptGraduate.
  ///
  /// In en, this message translates to:
  /// **'Graduation cap'**
  String get octopusOptGraduate;

  /// No description provided for @octopusOptChef.
  ///
  /// In en, this message translates to:
  /// **'Chef hat'**
  String get octopusOptChef;

  /// No description provided for @octopusOptFlower.
  ///
  /// In en, this message translates to:
  /// **'Flower'**
  String get octopusOptFlower;

  /// No description provided for @octopusOptRound.
  ///
  /// In en, this message translates to:
  /// **'Round'**
  String get octopusOptRound;

  /// No description provided for @octopusOptSun.
  ///
  /// In en, this message translates to:
  /// **'Sunglasses'**
  String get octopusOptSun;

  /// No description provided for @octopusOptStar.
  ///
  /// In en, this message translates to:
  /// **'Stars'**
  String get octopusOptStar;

  /// No description provided for @octopusOptHeart.
  ///
  /// In en, this message translates to:
  /// **'Hearts'**
  String get octopusOptHeart;

  /// No description provided for @balanceTapForDetails.
  ///
  /// In en, this message translates to:
  /// **'Your balance. Tap for the numbers.'**
  String get balanceTapForDetails;

  /// No description provided for @ledgerTitle.
  ///
  /// In en, this message translates to:
  /// **'My balance'**
  String get ledgerTitle;

  /// No description provided for @ledgerToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get ledgerToday;

  /// No description provided for @ledgerMonth.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get ledgerMonth;

  /// No description provided for @ledgerWeek.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get ledgerWeek;

  /// No description provided for @ledgerWhere.
  ///
  /// In en, this message translates to:
  /// **'Where they went (30 days)'**
  String get ledgerWhere;

  /// No description provided for @ledgerMoves.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get ledgerMoves;

  /// No description provided for @ledgerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No transactions yet.'**
  String get ledgerEmpty;

  /// No description provided for @ledgerNoPlan.
  ///
  /// In en, this message translates to:
  /// **'No plan yet: you chat with the free daily messages.'**
  String get ledgerNoPlan;

  /// No description provided for @ledgerError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your balance. Try again.'**
  String get ledgerError;

  /// No description provided for @ledgerRecharge.
  ///
  /// In en, this message translates to:
  /// **'Recharge & plans'**
  String get ledgerRecharge;

  /// No description provided for @ledgerKindMessage.
  ///
  /// In en, this message translates to:
  /// **'Chat messages'**
  String get ledgerKindMessage;

  /// No description provided for @ledgerKindShop.
  ///
  /// In en, this message translates to:
  /// **'Shop assistant'**
  String get ledgerKindShop;

  /// No description provided for @ledgerKindWhatsapp.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp messages'**
  String get ledgerKindWhatsapp;

  /// No description provided for @ledgerKindStudy.
  ///
  /// In en, this message translates to:
  /// **'Study mode'**
  String get ledgerKindStudy;

  /// No description provided for @ledgerKindImage.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get ledgerKindImage;

  /// No description provided for @ledgerKindFile.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get ledgerKindFile;

  /// No description provided for @ledgerKindRefund.
  ///
  /// In en, this message translates to:
  /// **'Given back'**
  String get ledgerKindRefund;

  /// No description provided for @ledgerKindPlan.
  ///
  /// In en, this message translates to:
  /// **'New plan'**
  String get ledgerKindPlan;

  /// No description provided for @ledgerKindGift.
  ///
  /// In en, this message translates to:
  /// **'Gift'**
  String get ledgerKindGift;

  /// No description provided for @ledgerKindOwner.
  ///
  /// In en, this message translates to:
  /// **'Adjusted by ChatFlex'**
  String get ledgerKindOwner;

  /// No description provided for @ledgerKindFailed.
  ///
  /// In en, this message translates to:
  /// **'Given back (reply failed)'**
  String get ledgerKindFailed;

  /// No description provided for @ledgerKindCard.
  ///
  /// In en, this message translates to:
  /// **'Recharge card'**
  String get ledgerKindCard;

  /// No description provided for @ledgerKindOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get ledgerKindOther;

  /// No description provided for @ledgerKindCancel.
  ///
  /// In en, this message translates to:
  /// **'Plan cancelled'**
  String get ledgerKindCancel;

  /// No description provided for @ledgerLeftOf.
  ///
  /// In en, this message translates to:
  /// **'{left} of {total} messages left'**
  String ledgerLeftOf(int left, int total);

  /// No description provided for @ledgerLastsAbout.
  ///
  /// In en, this message translates to:
  /// **'At this pace it lasts about {days} days'**
  String ledgerLastsAbout(int days);

  /// No description provided for @ledgerVoiceMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} voice min'**
  String ledgerVoiceMinutes(int minutes);

  /// No description provided for @ledgerImagesLeft.
  ///
  /// In en, this message translates to:
  /// **'{count} images'**
  String ledgerImagesLeft(int count);

  /// No description provided for @ledgerEndsOn.
  ///
  /// In en, this message translates to:
  /// **'Ends {date}'**
  String ledgerEndsOn(String date);

  /// No description provided for @characterTitle.
  ///
  /// In en, this message translates to:
  /// **'Who is it'**
  String get characterTitle;

  /// No description provided for @toneTitle.
  ///
  /// In en, this message translates to:
  /// **'Skin tone'**
  String get toneTitle;

  /// No description provided for @clothesColorTitle.
  ///
  /// In en, this message translates to:
  /// **'Clothes colour'**
  String get clothesColorTitle;

  /// No description provided for @furColorTitle.
  ///
  /// In en, this message translates to:
  /// **'Fur colour'**
  String get furColorTitle;

  /// No description provided for @octopusOptOctopus.
  ///
  /// In en, this message translates to:
  /// **'Octopus'**
  String get octopusOptOctopus;

  /// No description provided for @octopusOptCat.
  ///
  /// In en, this message translates to:
  /// **'Cat'**
  String get octopusOptCat;

  /// No description provided for @octopusOptBear.
  ///
  /// In en, this message translates to:
  /// **'Teddy bear'**
  String get octopusOptBear;

  /// No description provided for @octopusOptAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get octopusOptAnime;

  /// No description provided for @octopusOptWoman.
  ///
  /// In en, this message translates to:
  /// **'Woman'**
  String get octopusOptWoman;

  /// No description provided for @octopusOptMan.
  ///
  /// In en, this message translates to:
  /// **'Man'**
  String get octopusOptMan;

  /// No description provided for @octopusOptGirl.
  ///
  /// In en, this message translates to:
  /// **'Girl'**
  String get octopusOptGirl;

  /// No description provided for @octopusOptBoy.
  ///
  /// In en, this message translates to:
  /// **'Boy'**
  String get octopusOptBoy;

  /// No description provided for @octopusOptHaj.
  ///
  /// In en, this message translates to:
  /// **'Libyan haj'**
  String get octopusOptHaj;

  /// No description provided for @octopusOptHajja.
  ///
  /// In en, this message translates to:
  /// **'Grandma in rida'**
  String get octopusOptHajja;

  /// No description provided for @octopusOptTuareg.
  ///
  /// In en, this message translates to:
  /// **'Tuareg'**
  String get octopusOptTuareg;

  /// No description provided for @octopusOptBride.
  ///
  /// In en, this message translates to:
  /// **'Libyan bride'**
  String get octopusOptBride;

  /// No description provided for @octopusLibyanTitle.
  ///
  /// In en, this message translates to:
  /// **'Libyan characters'**
  String get octopusLibyanTitle;

  /// No description provided for @octopusOptBrown.
  ///
  /// In en, this message translates to:
  /// **'Brown'**
  String get octopusOptBrown;

  /// No description provided for @octopusOptGray.
  ///
  /// In en, this message translates to:
  /// **'Gray'**
  String get octopusOptGray;

  /// No description provided for @octopusOptHijab.
  ///
  /// In en, this message translates to:
  /// **'Hijab'**
  String get octopusOptHijab;

  /// No description provided for @toneLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get toneLight;

  /// No description provided for @toneTan.
  ///
  /// In en, this message translates to:
  /// **'Tan'**
  String get toneTan;

  /// No description provided for @toneBrown.
  ///
  /// In en, this message translates to:
  /// **'Brown'**
  String get toneBrown;

  /// No description provided for @toneDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get toneDark;

  /// No description provided for @locateTitle.
  ///
  /// In en, this message translates to:
  /// **'Where should we pick you up?'**
  String get locateTitle;

  /// No description provided for @locateDeliverTitle.
  ///
  /// In en, this message translates to:
  /// **'Where should we deliver?'**
  String get locateDeliverTitle;

  /// No description provided for @locateHint.
  ///
  /// In en, this message translates to:
  /// **'We take your location once, then show you the price.'**
  String get locateHint;

  /// No description provided for @locateButton.
  ///
  /// In en, this message translates to:
  /// **'Use my current location'**
  String get locateButton;

  /// No description provided for @locateWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your location…'**
  String get locateWaiting;

  /// No description provided for @locateFailed.
  ///
  /// In en, this message translates to:
  /// **'Your location did not arrive. Try again, or type the place\'s name.'**
  String get locateFailed;
}

class _ChatFlexLocalizationsDelegate
    extends LocalizationsDelegate<ChatFlexLocalizations> {
  const _ChatFlexLocalizationsDelegate();

  @override
  Future<ChatFlexLocalizations> load(Locale locale) {
    return SynchronousFuture<ChatFlexLocalizations>(
      lookupChatFlexLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_ChatFlexLocalizationsDelegate old) => false;
}

ChatFlexLocalizations lookupChatFlexLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return ChatFlexLocalizationsAr();
    case 'en':
      return ChatFlexLocalizationsEn();
  }

  throw FlutterError(
    'ChatFlexLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
