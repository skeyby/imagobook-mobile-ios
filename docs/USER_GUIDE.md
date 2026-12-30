# ImagoBook user guide

[Project home](../README.md) · [Support and FAQ](https://apps.brancatelli.it/imagobook/support/) · [Privacy policy](https://apps.brancatelli.it/imagobook/privacy/)

ImagoBook follows your system’s app language setting. It supports English
(the fallback), Italian and Finnish. Posts, comments and biographies stay
in their original language.

[Sign in](#sign-in) · [Browse](#browse-your-timeline) · [Publish](#publish-a-post) · [Discuss](#read-and-respond) · [Share](#share) · [Safety](#safety-and-account-settings) · [Limitations](#current-limitations)

## Sign in

Enter the address of the OpenBook server where you have an account. A
hostname such as `social.example.org` is enough. Select **Sign in with
OpenBook**, sign in on your instance’s website and authorize access.
The browser returns you to Home, titled **Imago**.

## Browse your timeline

Home shows posts from your personal timeline that contain photos or videos.
ImagoBook keeps fetching pages as you scroll, skipping text-only posts.
Pull down at the top of Home to refresh or select **Refresh** from the
account menu. Your avatar stays in the upper-right corner as you scroll.

| To… | On iPhone or iPad | On Mac |
| --- | --- | --- |
| Move through a carousel | Swipe horizontally or tap an arrow | Click an arrow |
| Open the selected item in its post | Tap the photo or caption | Click the photo or caption |
| Like or unlike the whole post | Double-tap the media | Double-click the media |
| Open the author’s profile | Tap the author’s name or avatar | Click the author’s name or avatar |

A red heart means you liked the post. Returning from a post preserves your
place in the feed and the selected carousel item.

### Photos and video

The feed requests full-size photos from your instance. Pinch to magnify a
photo up to 6×. On iPhone and iPad, move both fingers to pan. Release to
return to the original view. HDR depends on the file and display.

One visible video plays at a time, initially muted. Tap or click the video
to show playback controls and turn on sound. Close the controls with **×**
to restore carousel arrows and the double-tap gesture. Leaving the feed or
putting the app in the background stops playback. It resumes muted.

### People and hashtags

Select a highlighted hashtag or a full mention such as
`@alex@social.example.org` in a caption, comment or biography. Profiles
and hashtags use the same media feed as Home. For your own profile, open
the account menu and select your name.

On a profile, select the person-plus icon to follow someone or request
approval. A clock marks a pending request and a checkmark means you follow
the person. Select the clock or checkmark and confirm to withdraw the
request or unfollow. On a hashtag page, use the plus or checkmark to follow
or unfollow the topic when your instance supports it.

## Search profiles, hashtags and posts

Open the avatar menu and choose **Search**. Type at least two characters.
**All** shares the available space among hashtags, profiles and media posts.
On wide screens, hashtags and profiles sit side by side above the media grid.
When one category has few results, the others get more room. Scroll down
to see the remaining media posts in the preview. Choose a category to
browse further on supported instances.

Try `helsinki` for all categories, `@helsinki` for profiles or `#helsinki`
for hashtags. A checkmark marks hashtags you follow. You can also open a
valid hashtag directly if it is missing from the suggestions.

To look up a profile missing from suggestions, enter `@name@domain` or
`name@domain` in **All** or **Profiles** and press **Search** or Return.
You can also choose **Look up full address** when suggestions are empty.
On supported instances this may contact the remote server.

**Posts** searches posts on supported instances. The grid shows the first
photo or video of each matching media post. Landscape previews use two
spaces when available. Visible videos play together without sound.
Tap a thumbnail to open the full post and browse its
carousel. Sensitive media stay covered until you choose to reveal them in the post.

Choose a profile or hashtag to open its feed. Back returns to the results. Go back
again to leave search. The app keeps no search history.

## Publish a post

1. Select the camera at the bottom of Home. Take a photo, switch to video
   or choose media from your library.
2. Add more items with **+**. Use the arrows to select each item and
   describe it in **Alt text**. ImagoBook prefers HEIC for camera
   photos and converts HEIC and HEIF files to AVIF for upload when supported.
   It preserves HDR where possible and falls back to JPEG if needed.
   Your library originals stay unchanged.
3. Write one caption for the entire post. Choose the audience and decide
   whether to share a location or add a content warning. The warning can
   have an optional explanation.
4. Publish and wait for confirmation. Upload limits and video availability
   depend on your instance.

### Photo details and location

Post detail shows the camera settings supplied for the selected photo.
On supported instances you can enable sharing of selected EXIF fields in
your OpenBook account settings. These fields exclude GPS coordinates.
Original files served without conversion can still contain embedded metadata.

**Current location** is off by default. When you enable it, ImagoBook
sends your current coordinates to the instance to look up a nearby town.
The post shows the town if the lookup succeeds. This can differ from where
you took the photo.

### Uploading and processing

At 100%, the upload has finished but the server may still be processing
the post. If any item is a video, the whole carousel is processed together.
Keep the receipt open to check progress or visit your profile later.

Drafts are temporary. Stopping an upload cannot retract a post already
received by your instance. If the result is uncertain, check your profile
before sending again to avoid duplicates.

## Read and respond

The feed shows up to three lines of the caption. Open the post to see the
full text, date, any available publishing app and location, and the comment
thread. Select a quoted post to open the original. Other attachments,
including audio, appear as links in detail.

Write a comment at the bottom of the post. Comments support Markdown and
mentions. You need a verified email address and a post that allows comments.
Replies appear under their parent comments when available.

## Share

Open **•••** in post detail, or use the sharing control on a profile or
hashtag page.

- **Share to everyone** boosts an eligible post to your followers after
  confirmation. You can undo the boost and share the post again later.
- **Share on OpenBook** sends an item to one person. Search for the recipient,
  check the preview and add an optional message. This requires a verified
  email address and a compatible instance. Sharing preserves access rules.
- **Share externally** opens the system share sheet with a post URL, full
  profile handle or hashtag.

## Safety and account settings

A content warning covers the caption and media. You may see a blurred
preview. Select the cover to reveal the post or the crossed-out eye to
hide it again. The feed covers it again when it leaves the screen.

### Report or block

Use **•••** on a post or beside a comment to report it. Choose a reason
and optionally add up to 1,000 characters for your instance’s moderators.

You can also block someone from their profile, post or comment. Confirming
removes follows and pending requests in both directions. To unblock, select
the red lock on their profile or open **Settings → Blocked accounts**.
Unblocking does not restore follows or remove a block imposed by the other person.

### Disconnect or delete your account

Open **Settings** from the account menu or press **⌘,** on Mac. You’ll find
instance rules and contacts, support, privacy information and account actions.

Disconnecting removes the local session. It does not revoke access remotely.
Deleting your OpenBook account affects all clients. On supported instances
it requires a code sent by email and a final confirmation.

## Current limitations

- Remote profiles show posts known to your instance. Some posts or replies
  from other servers may be missing.
- You can write top-level text comments. You can read nested replies,
  but you can’t post one, edit a comment or attach media to a comment.
- Private sharing is outbound only. ImagoBook has no chat inbox or notification center.
- Video playback depends on formats supported by your device. If a video
  fails to load, use the retry control.
