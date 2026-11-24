import { cronJobs } from "convex/server";
import { internal } from "./_generated/api";

const crons = cronJobs();

// Convex cron schedules are UTC; Mexico City is UTC-6 all year.
crons.cron("midnight (00:01 Mexico City)", "1 6 * * *", internal.jobs.midnight, {});
crons.cron("morning pushes (08:07 Mexico City)", "7 14 * * *", internal.jobs.morningPushes, {});
crons.cron("due tomorrow reminders (09:00 Mexico City)", "0 15 * * *", internal.jobs.dueTomorrowReminders, {});
crons.cron("poll pending bank accounts", "17 */3 * * *", internal.bankAccounts.pollPending, {});
crons.cron("fail stuck CLABE registrations", "*/10 * * * *", internal.bankAccounts.failStuckRegistering, {});

export default crons;
