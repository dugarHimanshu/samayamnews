ALTER TABLE "app"."articles" ADD COLUMN "author_designation" text;--> statement-breakpoint
ALTER TABLE "app"."submissions" ADD COLUMN "author_designation" text;
--> statement-breakpoint
INSERT INTO "app"."categories" ("id", "slug", "name_en", "name_te", "name_hi", "sort_order", "is_active") VALUES
  (23, 'telangana', 'Telangana', 'తెలంగాణ', 'तेलंगाना', 15, true),
  (24, 'andhra-pradesh', 'Andhra Pradesh', 'ఆంధ్రప్రదేశ్', 'आंध्र प्रदेश', 16, true)
ON CONFLICT ("id") DO NOTHING;
