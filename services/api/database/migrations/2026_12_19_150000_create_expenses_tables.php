<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // «مصاريفي»: what a customer spent, read from a receipt photo or typed by hand. Amounts in LYD thousandths.
        Schema::create('expenses', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->date('spent_on');
            $table->string('merchant', 120)->nullable();
            $table->string('category', 16);
            $table->unsignedBigInteger('amount_milli');
            $table->unsignedBigInteger('original_milli')->nullable();
            $table->string('original_currency', 3)->nullable();
            $table->json('items')->nullable();
            $table->string('note', 300)->nullable();
            $table->string('source', 8)->default('manual');
            $table->timestamps();
            $table->index(['user_id', 'spent_on']);
        });
        Schema::create('expense_budgets', function (Blueprint $table) {
            $table->foreignId('user_id')->primary()->constrained()->cascadeOnDelete();
            $table->unsignedBigInteger('monthly_milli');
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('expense_budgets');
        Schema::dropIfExists('expenses');
    }
};
