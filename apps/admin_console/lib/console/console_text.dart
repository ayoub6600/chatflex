import 'package:flutter/widgets.dart';

/// Owner console wording (Arabic first, English second). Kept local to the console so the
/// shared design-system translations stay small.
class ConsoleText {
  const ConsoleText(this.ar);
  final bool ar;

  String _(String arabic, String english) => ar ? arabic : english;

  // Navigation
  String get navOverview => _('نظرة عامة', 'Overview');
  String get navUsers => _('المستخدمين', 'Users');
  String get navConversations => _('المحادثات', 'Conversations');
  String get navBilling => _('الباقات والمبيعات', 'Plans & sales');
  String get navModels => _('الموديلات', 'Models');
  String get navTeaching => _('تعليم اللهجة', 'Dialect teaching');
  String get navActivity => _('سجل العمليات', 'Activity log');
  String get navSettings => _('الإعدادات', 'Settings');
  String get ownerRole => _('المالك · مدير النظام', 'Owner · administrator');
  String get liveData => _('بيانات حقيقية', 'Live data');

  // Common
  String get refresh => _('تحديث', 'Refresh');
  String get retry => _('إعادة المحاولة', 'Retry');
  String get loadError => _(
    'تعذّر تحميل البيانات. تأكد من الاتصال وحاول مرة ثانية.',
    'Could not load data. Check the connection and try again.',
  );
  String get actionError => _(
    'تعذّر تنفيذ العملية. حاول مرة ثانية.',
    'The action failed. Please try again.',
  );
  String get cancel => _('إلغاء', 'Cancel');
  String get confirm => _('تأكيد', 'Confirm');
  String get save => _('حفظ', 'Save');
  String get close => _('إغلاق', 'Close');
  String get search => _('بحث', 'Search');
  String get all => _('الكل', 'All');
  String get none => _('لا يوجد', 'None');
  String get yes => _('نعم', 'Yes');
  String get no => _('لا', 'No');
  String get reason => _('السبب', 'Reason');
  String get reasonRequired => _('اكتب السبب', 'Enter a reason');
  String get done => _('تم بنجاح', 'Done');
  String get previous => _('السابق', 'Previous');
  String get next => _('التالي', 'Next');
  String pageOf(int page, int last) =>
      _('صفحة $page من $last', 'Page $page of $last');
  String totalCount(int total) => _('العدد: $total', 'Total: $total');
  String get dinar => _('د.ل', 'LYD');
  String get viewAll => _('عرض الكل', 'View all');
  String get open => _('فتح', 'Open');

  // Overview
  String get overviewIntro => _(
    'كل الأرقام هنا مباشرة من السيرفر.',
    'Every number here comes live from the server.',
  );
  String get usersMetric => _('المستخدمين', 'Users');
  String newThisWeek(int n) => _('$n جدد هذا الأسبوع', '$n new this week');
  String get messagesToday => _('رسائل اليوم', 'Messages today');
  String conversationsTotal(int n) =>
      _('$n محادثة إجمالًا', '$n conversations in total');
  String get activeSubscriptions =>
      _('اشتراكات فعّالة', 'Active subscriptions');
  String revenue30(String amount) =>
      _('مبيعات 30 يوم: $amount', '30-day sales: $amount');
  String get pendingQuestions => _('أسئلة تنتظرك', 'Questions waiting');
  String activeLessons(int n) =>
      _('$n درس لهجة فعّال', '$n active dialect lessons');
  String get unusedCards => _('كروت غير مستعملة', 'Unused cards');
  String redeemedCards(int n) => _('$n كرت مستعمل', '$n redeemed');
  String get aiToday => _('طلبات المساعد اليوم', 'Assistant requests today');
  String failedToday(int n) => _('$n فشلت', '$n failed');
  String providerLine(String provider, int used, int limit) => _(
    'المزود: $provider · $used من $limit',
    'Provider: $provider · $used of $limit',
  );
  String get last14Days => _('آخر 14 يوم', 'Last 14 days');
  String get messagesSeries => _('رسائل العملاء', 'Customer messages');
  String get signupsSeries => _('تسجيلات جديدة', 'New sign-ups');
  String get recentUsers => _('آخر المسجلين', 'Latest sign-ups');
  String get recentActivity => _('آخر العمليات', 'Latest activity');
  String get noActivity => _('لا توجد عمليات بعد.', 'No activity yet.');
  String get noUsersYet => _('لا يوجد مستخدمين بعد.', 'No users yet.');
  String get plansNotEnforced => _(
    'الباقات غير مفروضة حاليًا: العملاء يستخدمون المساعد بدون رصيد.',
    'Plans are not enforced yet: customers can chat without units.',
  );

  // Users
  String get usersTitle => _('المستخدمين', 'Users');
  String get usersIntro => _(
    'ابحث عن أي عميل، شوف رصيده ومحادثاته، وتحكم في حسابه.',
    'Find any customer, see their balance and chats, and manage their account.',
  );
  String get searchUsers =>
      _('ابحث بالاسم أو البريد', 'Search by name or email');
  String get filterSubscribed => _('مشتركين', 'Subscribed');
  String get filterUnverified => _('بريد غير مؤكد', 'Unverified');
  String get filterSuspended => _('موقوفين', 'Suspended');
  String get filterAdmins => _('مدراء', 'Admins');
  String get noUsers =>
      _('ما فيه مستخدمين يطابقوا البحث.', 'No users match this search.');
  String get admin => _('مدير', 'Admin');
  String get unverified => _('غير مؤكد', 'Unverified');
  String get verified => _('مؤكد', 'Verified');
  String get suspended => _('موقوف', 'Suspended');
  String get active => _('فعّال', 'Active');
  String units(int n) => _('$n رسالة', '$n messages');
  String chats(int n) => _('$n محادثة', '$n chats');
  String joined(String date) => _('سجّل $date', 'Joined $date');

  // User detail
  String get userDetails => _('تفاصيل المستخدم', 'User details');
  String get balance => _('الرصيد', 'Balance');
  String get remainingMessages => _('رسائل متبقية', 'messages left');
  String get grantPlan => _('منح باقة', 'Grant plan');
  String get adjustUnits => _('إضافة أو خصم رسائل', 'Add or remove messages');
  String get verifyEmail => _('تأكيد البريد', 'Verify email');
  String get sendReset => _('إرسال رابط كلمة مرور', 'Send password link');
  String get signOutDevices => _('خروج من كل الأجهزة', 'Sign out all devices');
  String get suspend => _('إيقاف الحساب', 'Suspend account');
  String get unsuspend => _('إعادة تفعيل الحساب', 'Reactivate account');
  String get suspendTitle => _('إيقاف هذا الحساب؟', 'Suspend this account?');
  String get suspendBody => _(
    'العميل ما يقدرش يدخل أو يستخدم المساعد، ويتم تسجيل خروجه من كل الأجهزة. تقدر ترجعه في أي وقت.',
    'The customer cannot sign in or use the assistant and is signed out everywhere. You can reactivate them any time.',
  );
  String suspendedBecause(String reason) =>
      _('موقوف: $reason', 'Suspended: $reason');
  String get unitsAmount =>
      _('عدد الرسائل (سالب للخصم)', 'Messages (negative to remove)');
  String get unitsInvalid =>
      _('اكتب رقم صحيح غير صفر', 'Enter a non-zero whole number');
  String get subscriptions => _('الاشتراكات', 'Subscriptions');
  String get noSubscriptions => _('ما عنده حتى اشتراك.', 'No subscriptions.');
  String get cancelSubscription => _('إنهاء الاشتراك', 'End subscription');
  String get cancelSubscriptionBody => _(
    'ينتهي الاشتراك الآن وتنحذف رسائله المتبقية.',
    'The subscription ends now and its remaining messages are removed.',
  );
  String get ended => _('منتهي', 'Ended');
  String until(String date) => _('حتى $date', 'until $date');
  String unitsOf(int left, int total) =>
      _('$left من $total رسالة', '$left of $total messages');
  String get ledger => _('حركة الرصيد', 'Balance history');
  String get noLedger => _('ما فيه حركات.', 'No entries.');
  String get conversationsSection => _('آخر المحادثات', 'Recent conversations');
  String get noConversations => _('ما فيه محادثات.', 'No conversations.');
  String messagesCount(int n) => _('$n رسالة', '$n messages');
  String get usage => _('الاستهلاك', 'Usage');
  String requestsCount(int n) => _('$n طلب للمساعد', '$n assistant requests');
  String tokens(int input, int output) =>
      _('توكنز: $input داخل · $output خارج', 'Tokens: $input in · $output out');
  String devices(int n) => _('أجهزة مسجلة: $n', 'Signed-in devices: $n');
  String devicesSignedOut(int n) =>
      _('تم تسجيل الخروج من $n جهاز', 'Signed out of $n devices');
  String get resetSent => _(
    'تم إرسال رابط تغيير كلمة المرور لبريده.',
    'Password link sent to their email.',
  );
  String get mailUnavailable => _(
    'البريد غير مفعّل على السيرفر بعد، ما نقدروش نرسل الرابط.',
    'Email is not set up on the server yet, so the link cannot be sent.',
  );
  String get cannotSuspendAdmin =>
      _('ما ينفعش توقف حساب مدير.', 'Admin accounts cannot be suspended.');
  String get noActiveSubscription => _(
    'العميل ما عنده اشتراك فعّال. امنحه باقة أولًا.',
    'The customer has no active subscription. Grant a plan first.',
  );
  String get nothingToRemove =>
      _('ما فيه رسائل متبقية للخصم.', 'There are no messages left to remove.');
  String get ledgerGrant => _('منح باقة', 'Plan granted');
  String get ledgerConsume => _('رسالة', 'Message');
  String get ledgerRefund => _('استرجاع', 'Refund');
  String get ledgerAdjust => _('تعديل يدوي', 'Manual adjustment');
  String get ledgerCancel => _('إنهاء اشتراك', 'Subscription ended');
  String get sourceCard => _('كرت شحن', 'Recharge card');
  String get sourceManual => _('دفع يدوي', 'Manual payment');
  String get sourceMoamalat => _('بطاقة مصرفية', 'Bank card');
  String get sourceLypay => _('تحويل الواي باي', 'LYPay transfer');
  String get tabLypay => _('الواي باي', 'LYPay');
  String get lypayPending => _('تنتظر المراجعة', 'Waiting for review');
  String get lypayApproved => _('مقبول', 'Approved');
  String get lypayRejected => _('مرفوض', 'Rejected');
  String get lypayNone => _('ما فيش طلبات تحويل.', 'No transfer requests.');
  String get lypayApprove => _('قبول وتفعيل الباقة', 'Approve and activate');
  String get lypayApproveBody => _(
    'تأكد إن المبلغ وصل فعلاً لحساب الشركة قبل ما تقبل. القبول يفعّل الباقة للزبون مرة وحدة.',
    'Check that the money actually reached the company account first. Approving activates the plan once.',
  );
  String get lypayApproveShort => _('قبول', 'Approve');
  String get lypayReject => _('رفض', 'Reject');
  String get lypayRejectReason =>
      _('سبب الرفض (يشوفه الزبون)', 'Reason (the customer sees it)');
  String get lypayDuplicate =>
      _('نفس الصورة تبعتت قبل', 'Same picture sent before');
  String get lypayReceipt => _('صورة الإيصال', 'Receipt');
  String get lypaySettings => _('حساب التحويل', 'Transfer account');
  String get lypayEnabled =>
      _('الواي باي مفعّل للزبائن', 'LYPay is on for customers');
  String get lypayBank => _('المصرف', 'Bank');
  String get lypayAccountName => _('اسم الحساب', 'Account name');
  String get lypayAccountNumber => _('رقم الحساب', 'Account number');
  String get lypayIban => _('IBAN', 'IBAN');
  String get lypayNote => _('ملاحظة للزبون', 'Note for the customer');
  String get choosePlan => _('اختر الباقة', 'Choose a plan');
  String get paymentReference => _(
    'مرجع الدفع (رقم إيصال أو ملاحظة)',
    'Payment reference (receipt no. or note)',
  );
  String get noPlans => _(
    'ما فيه باقات. أضف باقة من صفحة الباقات أولًا.',
    'No plans yet. Add one in Plans first.',
  );
  String get planGranted => _('تم منح الباقة.', 'Plan granted.');
  String get viewConversations => _('كل محادثاته', 'All their chats');

  // Conversations
  String get conversationsTitle => _('المحادثات', 'Conversations');
  String get conversationsIntro => _(
    'تابع جودة ردود المساعد مع العملاء (عرض فقط، وكل فتح يتسجل في السجل).',
    'Follow assistant quality with customers (read only; every view is logged).',
  );
  String get searchConversations =>
      _('ابحث بالعنوان أو بريد العميل', 'Search by title or customer email');
  String get noConversationsFound =>
      _('ما فيه محادثات.', 'No conversations found.');
  String waitingQuestions(int n) => _('$n سؤال ينتظرك', '$n waiting');
  String get customer => _('العميل', 'Customer');
  String get assistant => _('المساعد', 'Assistant');
  String get openCustomer => _('ملف العميل', 'Customer profile');
  String filteredBy(String email) => _('محادثات $email', 'Chats of $email');
  String get clearFilter => _('إزالة الفلتر', 'Clear filter');

  // Activity
  String get tabErrors => _('الأخطاء', 'Errors');
  String get errorOpen => _('مفتوحة', 'Open');
  String get errorResolved => _('محلولة', 'Resolved');
  String get errorIgnored => _('متجاهلة', 'Ignored');
  String get errorsToday => _('مرات آخر 24 ساعة', 'Hits in 24 h');
  String get noErrors => _('ما فيش أخطاء. 👌', 'No errors. 👌');
  String get errorResolve => _('اتحلت', 'Mark fixed');
  String get errorIgnore => _('تجاهل', 'Ignore');
  String get errorReopen => _('افتح من جديد', 'Reopen');
  String get errorNote => _('السبب والحل', 'Cause and fix');
  String get tabUnmet => _('طلبات ما تنفذتش', 'Unmet requests');
  String get unmetOpen => _('تستنى', 'Waiting');
  String get unmetSolved => _('اتعلّمها', 'Taught');
  String get unmetDismissed => _('مش حنديروها', 'Won\'t do');
  String get unmetKinds => _('أنواع الطلبات', 'Kinds');
  String get unmetToday => _('آخر 24 ساعة', 'Last 24 h');
  String get unmetAnsweredAgain =>
      _('زباين رجعلهم برد جديد', 'Customers answered again');
  String get noUnmet => _(
    'ما فيش طلبات تستنى. المساعد قدر على كل شي. 👌',
    'Nothing waiting. The assistant handled everything. 👌',
  );
  String unmetCount(int times, int customers) =>
      _('$times مرة · $customers زبون', '$times times · $customers customers');
  String get unmetNeed => _('شن كان ناقصه', 'What it was missing');
  String get unmetTeach => _('علّمه كيف ينفذها', 'Teach it how');
  String get unmetTeachHint => _(
    'اكتب كيف يتعامل مع الطلب هذا بأحسن طريقة (رابط، خطوات، رقم، بديل…). يتطبق على كل المحادثات من توا.',
    'Write the best way to handle this request (a link, steps, a number, an alternative…). It applies to every chat from now on.',
  );
  String get unmetHow => _('الطريقة', 'How');
  String get unmetAnswerTitle => _('نرجعوا للزباين؟', 'Answer the customers?');
  String unmetAnswerBody(int customers) => _(
    'المساعد يرجع للزباين اللي طلبوها ($customers زبون، آخر 30 يوم) ويرد عليهم من جديد بالطريقة اللي علّمتها، ويوصلهم إشعار.',
    'The assistant goes back to the customers who asked ($customers, last 30 days) with a new answer and a notification.',
  );
  String get unmetAnswerYes => _('رجعلهم', 'Answer them');
  String get unmetAnswerNo => _('لا، بس علّمه', 'Just teach it');
  String unmetSolvedNotice(int solved, int retrying) => _(
    'تمام ✅ اتعلّمها. $retrying زبون بيوصله رد جديد.',
    'Done ✅ Taught. $retrying customers will get a new answer.',
  );
  String get unmetDismiss => _('مش حنديروها', 'Won\'t do');
  String get unmetReopen => _('رجّعها للقائمة', 'Back to the list');
  String get unmetRetrySent => _('وصله رد جديد', 'Answered again');
  String get unmetRetryStill => _('حاول وما قدرش', 'Tried, still couldn\'t');
  String get unmetRetryQueued => _('قاعد يرد…', 'Answering…');
  String get unmetRetryFailed => _('فشل الرد', 'Answer failed');
  String get errorFirstSeen => _('أول مرة', 'First seen');
  String get errorLastSeen => _('آخر مرة', 'Last seen');
  String get activityTitle => _('سجل العمليات', 'Activity log');
  String get tabRequests => _('طلبات المساعد', 'Assistant requests');
  String get tabAudit => _('سجل الإدارة', 'Admin audit');
  String get last30Days =>
      _('آخر 30 يوم حسب المزود', 'Last 30 days by provider');
  String get noRequests => _('ما فيه طلبات.', 'No requests.');
  String get statusCompleted => _('مكتمل', 'Completed');
  String get statusFailed => _('فشل', 'Failed');
  String get statusPending => _('قيد التنفيذ', 'Pending');
  String get noAudit => _('ما فيه أحداث.', 'No events.');
  String get system => _('النظام', 'System');
  String get groupSessions => _('الدخول', 'Sign-ins');
  String get groupBilling => _('المبيعات', 'Billing');
  String get groupUsers => _('المستخدمين', 'Users');
  String get groupAi => _('المساعد', 'Assistant');
  String get groupTeaching => _('التعليم', 'Teaching');
  String eventLabel(String event) => switch (event) {
    'session.login' => _('دخول للوحة', 'Signed in'),
    'session.logout' => _('خروج من اللوحة', 'Signed out'),
    'billing.plan.created' => _('إضافة باقة', 'Plan created'),
    'billing.plan.updated' => _('تعديل باقة', 'Plan updated'),
    'billing.cards.generated' => _('توليد كروت شحن', 'Cards generated'),
    'billing.plan.granted' => _('منح باقة لعميل', 'Plan granted'),
    'billing.units.adjusted' => _('تعديل رصيد عميل', 'Balance adjusted'),
    'billing.subscription.cancelled' => _('إنهاء اشتراك', 'Subscription ended'),
    'billing.card.voided' => _('إلغاء كرت', 'Card voided'),
    'billing.batch.voided' => _('إلغاء دفعة كروت', 'Batch voided'),
    'user.suspended' => _('إيقاف حساب', 'Account suspended'),
    'user.unsuspended' => _('إعادة تفعيل حساب', 'Account reactivated'),
    'user.email_verified' => _('تأكيد بريد عميل', 'Email verified'),
    'user.sessions_revoked' => _('خروج عميل من أجهزته', 'Devices signed out'),
    'user.password_reset_sent' => _(
      'إرسال رابط كلمة مرور',
      'Password link sent',
    ),
    'conversation.viewed' => _('فتح محادثة عميل', 'Conversation viewed'),
    'account.password.changed' => _(
      'تغيير كلمة مرور المالك',
      'Owner password changed',
    ),
    'account.profile.updated' => _('تعديل اسم المالك', 'Owner name updated'),
    'ai.settings.updated' => _(
      'تعديل إعدادات المساعد',
      'Assistant settings changed',
    ),
    'role.granted.console' => _('منح صلاحية مدير', 'Admin granted'),
    'role.revoked.console' => _('سحب صلاحية مدير', 'Admin revoked'),
    _ when event.startsWith('teaching.') => _(
      'تعليم اللهجة',
      'Dialect teaching',
    ),
    _ => event,
  };

  // Billing / sales
  String get tabPlans => _('الباقات والكروت', 'Plans & cards');
  String get tabSales => _('المبيعات', 'Sales');
  String get tabCards => _('مخزون الكروت', 'Card inventory');
  String get salesMonth => _('مبيعات هذا الشهر', 'Sales this month');
  String salesCount(int n) => _('$n اشتراك', '$n subscriptions');
  String get salesAll => _('كل المبيعات', 'All-time sales');
  String get filterActive => _('فعّالة', 'Active');
  String get filterEnded => _('منتهية', 'Ended');
  String get noSales => _('ما فيه مبيعات بعد.', 'No sales yet.');
  String get batches => _('الدفعات', 'Batches');
  String batchLine(int unused, int total) =>
      _('$unused متاح من $total', '$unused of $total unused');
  String get cardUnused => _('متاح', 'Unused');
  String get cardRedeemed => _('مستعمل', 'Redeemed');
  String get cardVoid => _('ملغي', 'Void');
  String get voidCard => _('إلغاء الكرت', 'Void card');
  String get voidCardBody => _(
    'الكرت الملغي ما يقدرش أي حد يشحن بيه. استعملها لو الكرت ضاع أو انسرق.',
    'A void card can never be redeemed. Use this if a card was lost or leaked.',
  );
  String get voidBatch =>
      _('إلغاء كل المتاح في الدفعة', 'Void all unused in batch');
  String voidBatchBody(String batch) => _(
    'كل الكروت غير المستعملة في الدفعة $batch تتلغى نهائيًا.',
    'Every unused card in batch $batch will be voided permanently.',
  );
  String voidedCount(int n) => _('تم إلغاء $n كرت', '$n cards voided');
  String get noCards => _('ما فيه كروت.', 'No cards.');
  String redeemedBy(String email) => _('شحنه $email', 'Redeemed by $email');

  // Settings
  String get settingsTitle => _('الإعدادات', 'Settings');
  String get account => _('حسابك', 'Your account');
  String get name => _('الاسم', 'Name');
  String get email => _('البريد', 'Email');
  String get editName => _('تعديل الاسم', 'Edit name');
  String get changePassword => _('تغيير كلمة المرور', 'Change password');
  String get currentPassword => _('كلمة المرور الحالية', 'Current password');
  String get newPassword => _(
    'كلمة المرور الجديدة (12 حرف على الأقل)',
    'New password (12+ characters)',
  );
  String get repeatPassword =>
      _('أعد كتابة كلمة المرور الجديدة', 'Repeat the new password');
  String get passwordsDiffer =>
      _('كلمتا المرور غير متطابقتين', 'Passwords do not match');
  String get passwordShort =>
      _('لازم 12 حرف على الأقل', 'At least 12 characters');
  String get passwordChanged => _(
    'تم تغيير كلمة المرور، وتم الخروج من الأجهزة الأخرى.',
    'Password changed and other devices signed out.',
  );
  String get systemStatus => _('حالة النظام', 'System status');
  String get environment => _('البيئة', 'Environment');
  String get release => _('الإصدار', 'Release');
  String get database => _('قاعدة البيانات', 'Database');
  String get mail => _('البريد الإلكتروني', 'Email delivery');
  String get plansEnforced => _('فرض الباقات على العملاء', 'Plans enforced');
  String get activeProvider => _('مزود الذكاء الحالي', 'Active AI provider');
  String get fallbacks => _('المزودين الاحتياطيين', 'Fallback providers');
  String get serverKeys =>
      _('مفاتيح المزودين على السيرفر', 'Provider keys on the server');
  String get configured => _('موجود', 'Configured');
  String get missing => _('غير موجود', 'Missing');
  String get working => _('يعمل', 'Working');
  String get notWorking => _('لا يعمل', 'Not working');
  String get features => _('الميزات التجريبية', 'Feature flags');
  String get admins => _('حسابات المدراء', 'Admin accounts');
  String get adminsHint => _(
    'إضافة مدير جديد تتم من السيرفر بأمر chatflex:admin للأمان.',
    'New admins are added on the server with chatflex:admin for safety.',
  );
  String get serverSettingsHint => _(
    'المفاتيح وفرض الباقات تتغير من ملف .env على السيرفر، وما تنعرضش هنا أبدًا.',
    'Keys and plan enforcement are changed in the server .env file and are never shown here.',
  );
  String get language => _('اللغة', 'Language');
  String get languageHint => _(
    'اللغة تتغير من زر اللغة فوق.',
    'Change the language from the language button at the top.',
  );
  String featureName(String key) => switch (key) {
    'realtime_voice' => _('المحادثة الصوتية المباشرة', 'Realtime voice'),
    'employee_agents' => _('الموظفون الذكيون', 'Smart employees'),
    'desktop_tools' => _('أدوات سطح المكتب', 'Desktop tools'),
    _ => key,
  };
  String providerName(String? id) => switch (id) {
    'mock' => _('تجريبي محلي', 'Local mock'),
    'openrouter_free' => _('OpenRouter المجاني', 'OpenRouter free'),
    'deepseek' => 'DeepSeek',
    'openai' => 'OpenAI',
    null || '' => '—',
    _ => id,
  };
}

extension ConsoleTextContext on BuildContext {
  ConsoleText get tx =>
      ConsoleText(Localizations.localeOf(this).languageCode == 'ar');
}
