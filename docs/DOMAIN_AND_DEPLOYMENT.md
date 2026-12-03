# الدومين والنشر

## الوضع الحالي (3 ديسمبر 2026)

- العنوان: `https://chatflex.aljidartech.com` (شهادة Let's Encrypt لين 2027-03-03).
- السيرفر: `72.60.39.196` بلوحة CloudPanel على Ubuntu 24.04، PHP 8.4، MySQL وRedis. نفس السيرفر عليه تطبيقات إنتاج ثانية (Taxista وغيرها)، فما يتغير فيه إلا موقع ChatFlex.
- مستخدم الموقع `chatflex`. مجلد النشر `/home/chatflex/deploy` (فيه `releases/` و`shared/.env` و`shared/storage` و`current`)، ومجلد الموقع `/home/chatflex/htdocs/chatflex.aljidartech.com` رابط (symlink) لـ `/home/chatflex/deploy/current/public`.
- أول نشر تم يوم 3 ديسمبر 2026 (النسخة `bf0e2f1`)، وكل الـ migrations اشتغلت، والـ cron مركب.
- مفاتيح SSH (root) موجودة على ماك المالك فقط؛ النشر يمر من جلسة على جهازه، والسكربت نفسه يشتغل كمستخدم `chatflex` مش root.

## الشكل على الدومين

```text
https://chatflex.aljidartech.com/          يحوّل لتطبيق الزبون
https://chatflex.aljidartech.com/app/      تطبيق الزبون (Flutter Web)
https://chatflex.aljidartech.com/console/  لوحة الأدمن (Flutter Web)
https://chatflex.aljidartech.com/api/v1/   واجهة الزبون (Laravel)
https://chatflex.aljidartech.com/admin/    واجهة الأدمن (Laravel)
```

كلهم على نفس الأصل (origin)، فما نحتاجوش CORS، وكوكي جلسة الأدمن تشتغل عادي.

## إعداد لمرة وحدة على السيرفر

1. (تم) مجلد الموقع رابط لـ `/home/chatflex/deploy/current/public`، وPHP 8.4، والـ vhost فيه `try_files $uri $uri/ /index.php?$args`.
2. اعمل قاعدة بيانات MySQL ومستخدم خاص بـ ChatFlex من CloudPanel.
3. (تم) كمستخدم `chatflex`، اعمل `/home/chatflex/deploy/shared/.env`، بالصلاحية `600`، على أساس `services/api/.env.example` مع:
   ```text
   APP_ENV=production
   APP_DEBUG=false
   APP_URL=https://chatflex.aljidartech.com
   APP_KEY=        # php artisan key:generate --show
   DB_CONNECTION=mysql
   DB_DATABASE=... DB_USERNAME=... DB_PASSWORD=...
   SESSION_SECURE_COOKIE=true
   CHATFLEX_AI_PROVIDER=mock
   CHATFLEX_PUBLIC_APP_URL=https://chatflex.aljidartech.com/app
   ```
   المفاتيح (DeepSeek وغيرها) تنحط هني فقط، وما تدخلش Git ولا الشات.
4. Cron للمستخدم `chatflex`:
   ```text
   * * * * * cd /home/chatflex/deploy/current && php8.4 artisan schedule:run >/dev/null 2>&1
   * * * * * cd /home/chatflex/deploy/current && php8.4 artisan queue:work --stop-when-empty --max-time=55 >/dev/null 2>&1
   ```
5. أول حساب أدمن: سجّل حساب عادي من التطبيق، وبعدها:
   `php8.4 current/artisan tinker --execute 'App\Models\User::where("email", "<email>")->update(["is_admin" => true]);'`

## كل نشر

1. من GitHub Actions شغّل **Release build** (يبني Laravel بدون حزم التطوير، وتطبيق الزبون ولوحة الأدمن بعنوان الـ API). ينتج ملف `chatflex-<sha>.tar.gz`.
2. من الماك (لو `gh` مش مركب، نزّل الملف `chatflex-release` من صفحة الـ run في GitHub Actions):
   ```bash
   gh run download <run-id> -R ayoub6600/chatflex -n chatflex-release -D /tmp/chatflex-release
   scp /tmp/chatflex-release/chatflex-*.tar.gz deploy/install_release.sh root@72.60.39.196:/tmp/
   ssh root@72.60.39.196 'chown chatflex: /tmp/chatflex-*.tar.gz /tmp/install_release.sh && sudo -u chatflex bash /tmp/install_release.sh /tmp/chatflex-<sha>.tar.gz'
   ```
3. السكربت (افتراضيًا على `/home/chatflex/deploy`، ويتغير بـ `CHATFLEX_BASE`) يفك النسخة في `releases/`، يربط `.env` و`storage` المشتركة، يشغّل `migrate --force` و`optimize`، ويحوّل `current` للنسخة الجديدة، ويخلي آخر 5 نسخ.
4. تأكد: `curl -s https://chatflex.aljidartech.com/up`، وافتح `/app/` و`/console/`.

## الرجوع لنسخة قبل

```bash
ssh root@72.60.39.196 'sudo -u chatflex bash /tmp/install_release.sh --rollback'
```

الرجوع يغيّر الكود فقط؛ تغييرات قاعدة البيانات ما ترجعش، فاعمل نسخة احتياطية للقاعدة من CloudPanel قبل أي نشر فيه migrations.
