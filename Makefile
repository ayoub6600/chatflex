.PHONY: bootstrap check analyze test format run-api run-customer run-admin

bootstrap:
	cd services/api && composer install --no-interaction
	cd apps/customer_app && flutter pub get
	cd apps/admin_console && flutter pub get
	cd packages/design_system && flutter pub get
	cd packages/shared_models && flutter pub get
	cd packages/api_client && flutter pub get

format:
	dart format apps packages
	cd services/api && vendor/bin/pint

analyze:
	cd apps/customer_app && flutter analyze
	cd apps/admin_console && flutter analyze
	cd packages/design_system && flutter analyze
	cd packages/shared_models && flutter analyze
	cd packages/api_client && flutter analyze

test:
	cd apps/customer_app && flutter test
	cd apps/admin_console && flutter test
	cd packages/design_system && flutter test
	cd packages/shared_models && flutter test
	cd packages/api_client && flutter test
	cd services/api && php artisan test

check: analyze test

run-api:
	cd services/api && php artisan serve

run-customer:
	cd apps/customer_app && flutter run -d chrome

run-admin:
	cd apps/admin_console && flutter run -d chrome

