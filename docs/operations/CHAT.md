# School chat

Update the API and the Flutter client together. Back up the school database before upgrading. The StaffChat migration adds the ChatMessages table and its indexes. No separate messaging service is required.

Open **Chat** in the navigation menu or use Ctrl+K and search for Chat. Select the conversation, type a message and press Enter or tap Send. On a phone, the back arrow returns to the conversation list. Search by name, class or conversation type. Refresh the list after assignment changes.

- **Class** includes parents, assigned teachers, the class teacher, principals and school administrators. Each group belongs to one section and academic year. Everyone in the group can see sender names and previous messages. Keep individual grades, disciplinary details and medical information out of group discussions.
- **All staff** is for employees across the school.
- **Direct** is for two employees. Parent accounts have no access to the staff directory or employee conversations.

Parent access requires a guardian account linked to an active student, a verified and unrevoked relationship with permission to receive notices, and an active enrolment in the section. Each linked child can grant access to their own section. Archived academic years are excluded. Removing the link or assignment ends access on the next server request unless another valid membership applies.

Open conversations check for updates every two seconds in the foreground. Earlier messages load in pages of 50. Messages are text only, up to 2,000 characters. Failed sends keep a draft in memory while Chat is open. A retry in the same conversation uses the same message identifier. There are no background push alerts. The database and backups contain message text and sender names. Apply school retention and backup policies accordingly.
