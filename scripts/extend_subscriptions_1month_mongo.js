// ============================================================================
// Extend all active model portfolio subscriptions by 1 month (30 days)
// Target: existing 300+ subscribers on AQ backend (MongoDB)
// ============================================================================
//
// Database: tidi (on MongoDB Atlas)
// Collection: subscriptions
// Connection: mongosh "mongodb+srv://cluster0.byn7enl.mongodb.net/tidi"
//
// Run with:
//   mongosh "mongodb+srv://alphaqurak:R2avi@1234@cluster0.byn7enl.mongodb.net/tidi" extend_subscriptions_1month_mongo.js
//
// ============================================================================

// Step 1: Preview — see which subscriptions will be extended
print("\n========== ACTIVE SUBSCRIPTIONS TO EXTEND ==========\n");

const activeSubscriptions = db.subscriptions.find(
  { status: "active" },
  {
    user_email: 1,
    plan_id: 1,
    start_date: 1,
    end_date: 1,
    amount: 1,
    extension_count: 1,
    status: 1,
  }
).sort({ end_date: 1 }).toArray();

activeSubscriptions.forEach((sub) => {
  const newEndDate = new Date(sub.end_date);
  newEndDate.setDate(newEndDate.getDate() + 30);
  print(
    `  ${sub.user_email || "N/A"} | current_expiry: ${sub.end_date.toISOString().split("T")[0]} | new_expiry: ${newEndDate.toISOString().split("T")[0]} | amount: ${sub.amount || 0}`
  );
});

print(`\nTotal active subscriptions: ${activeSubscriptions.length}`);

// Step 2: Count all statuses
print("\n========== SUBSCRIPTION COUNTS BY STATUS ==========\n");
db.subscriptions.aggregate([
  { $group: { _id: "$status", count: { $sum: 1 } } },
  { $sort: { count: -1 } }
]).forEach((r) => print(`  ${r._id}: ${r.count}`));

// ============================================================================
// Step 3: EXTEND — Uncomment the block below to actually extend
// ============================================================================
// This adds 30 days to end_date for all active subscriptions.
// It records the extension in extension_history and increments extension_count.
//
// IMPORTANT: Run the preview above first to verify the list looks correct.
// ============================================================================

/*
print("\n========== EXTENDING SUBSCRIPTIONS ==========\n");

const toExtend = db.subscriptions.find({ status: "active" }).toArray();
let extended = 0;

toExtend.forEach((sub) => {
  const previousEndDate = sub.end_date;
  const newEndDate = new Date(previousEndDate);
  newEndDate.setDate(newEndDate.getDate() + 30);

  db.subscriptions.updateOne(
    { _id: sub._id },
    {
      $set: {
        end_date: newEndDate,
        is_extended: true,
        last_extension_date: new Date(),
        updated_at: new Date(),
      },
      $inc: {
        extension_count: 1,
      },
      $push: {
        extension_history: {
          extended_on: new Date(),
          previous_end_date: previousEndDate,
          new_end_date: newEndDate,
          extension_reason: "Promotional 1-month extension for existing subscribers",
        },
      },
    }
  );

  extended++;
  print(
    `  Extended: ${sub.user_email || sub._id} | ${previousEndDate.toISOString().split("T")[0]} -> ${newEndDate.toISOString().split("T")[0]}`
  );
});

print(`\nTotal extended: ${extended}`);
*/
