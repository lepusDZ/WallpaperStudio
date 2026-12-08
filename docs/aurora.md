# Checking Aurora on a Mac

Build the WallpaperStudio scheme with the Metal toolchain installed. The app compiles the bundled `Aurora.metal` shader into its default library. Schema-2 packages can configure this bundled shader. See [native content](native-content.md).

1. Start with a video on the desktop. Choose **Create Scene…**, select **Aurora**, then **Add to Library**. Resize the inspector and move the window between displays with different backing scales. The gradient should fill the preview while the desktop video keeps playing.
2. Apply Aurora to one display. Close the preview, then the window. On a second display, check that a video still loops and responds to Fill, Fit and Stretch. Reopen the library and switch the first display between video and Aurora.
3. With the preview closed, use Metal System Trace to compare desktop submissions on power, battery and Low Power Mode. The default requests are 60, 30 and 15 frames per second respectively. A lower profile limit takes precedence. The preview requests at most 30. Display timing and load can affect the delivered rate.
4. Enable **Pause wallpapers in Low Power Mode** and enter Low Power Mode. Check that continuous rendering stops after suspension. A resize or appearance edit can request a still frame. Already submitted work may finish. Resume and check that the animation continues from the same phase. Repeat with display sleep and wake.
5. Capture a frame in Xcode. Check for one full-screen triangle and no pipeline creation in the draw loop. Repeat preview open/close and display reconnect cycles with Allocations. Check that old views and drawables are released.
6. Relaunch with Aurora assigned. Check its title, favorite and display assignment, then remove it. Check that the assignment clears and video files remain intact.

7. In **Starters**, customize Dunes and Ripples. Enable **React to pointer** and move across the preview, then across the assigned desktop. Check Finder clicks, Reduce Motion, a display to the left of the main screen, and the experimental span layout where available.
