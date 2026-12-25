CREATE TABLE "app"."comment_reports" (
	"comment_id" uuid NOT NULL,
	"reporter_id" uuid NOT NULL,
	"reason" text NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"resolved_at" timestamp with time zone,
	CONSTRAINT "comment_reports_pk" PRIMARY KEY("comment_id","reporter_id")
);
--> statement-breakpoint
CREATE TABLE "app"."user_blocks" (
	"user_id" uuid NOT NULL,
	"blocked_id" uuid NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "user_blocks_pk" PRIMARY KEY("user_id","blocked_id")
);
--> statement-breakpoint
ALTER TABLE "app"."comment_reports" ADD CONSTRAINT "comment_reports_comment_id_fk" FOREIGN KEY ("comment_id") REFERENCES "app"."comments"("id") ON DELETE cascade;--> statement-breakpoint
ALTER TABLE "app"."comment_reports" ADD CONSTRAINT "comment_reports_reporter_id_fk" FOREIGN KEY ("reporter_id") REFERENCES "app"."profiles"("id") ON DELETE cascade;--> statement-breakpoint
ALTER TABLE "app"."user_blocks" ADD CONSTRAINT "user_blocks_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "app"."profiles"("id") ON DELETE cascade;--> statement-breakpoint
ALTER TABLE "app"."user_blocks" ADD CONSTRAINT "user_blocks_blocked_id_fk" FOREIGN KEY ("blocked_id") REFERENCES "app"."profiles"("id") ON DELETE cascade;--> statement-breakpoint
CREATE INDEX "comment_reports_open_idx" ON "app"."comment_reports" USING btree ("created_at") WHERE resolved_at IS NULL;--> statement-breakpoint
CREATE INDEX "comment_reports_reporter_idx" ON "app"."comment_reports" USING btree ("reporter_id","created_at");
