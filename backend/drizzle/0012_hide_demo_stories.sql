-- The made-up stories used while building the app must not be public. Hidden, not deleted: an editor can
-- republish them. The second line is one test story from 14 November 2026.
UPDATE "app"."articles" SET "status" = 'unpublished' WHERE "source" = 'Samayam Demo Desk' AND "status" = 'live';--> statement-breakpoint
UPDATE "app"."articles" SET "status" = 'unpublished' WHERE "author_name" = 'Test Freelancer' AND "title" = 'Warangal market sees record arrivals' AND "status" = 'live';
