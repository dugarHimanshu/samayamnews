ALTER TABLE "app"."wishes" ADD COLUMN "from_photo_media_id" uuid REFERENCES "app"."media"("id");--> statement-breakpoint
ALTER TABLE "app"."wishes" ADD COLUMN "from_details" text;--> statement-breakpoint
ALTER TABLE "app"."wishes" ADD COLUMN "spouse_photo_media_id" uuid REFERENCES "app"."media"("id");
