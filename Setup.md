# Set up Playdrop on a second iPhone

You need iOS 17 or later, Wi-Fi and a computer for the first SideStore setup. Once this works, the phone can run daily maintenance on its own. Keep your Apple Account and pairing file private.

## Install once

1. Follow [SideStore’s setup guide](https://docs.sidestore.io/docs/installation/prerequisites) on **this iPhone**. Use its own Apple Account and a fresh pairing file made for this phone. Set up LocalDevVPN and sign in to SideStore. Confirm **My Apps → Refresh All** works on Wi-Fi before proceeding.
2. In **SideStore → Sources → +**, paste the address below. Install **Playdrop 1.3 or newer** from the source. Already have Playdrop? Update over it with the same account to keep your videos.

   ```text
   https://github.com/hmantis38/Playdrop/releases/latest/download/source.json
   ```

3. Open Playdrop once. [Download Playdrop Care](https://github.com/hmantis38/Playdrop/releases/latest/download/Playdrop-Care.shortcut) or open the shortcut file you were sent in Files. Review it and tap **Add Shortcut**. If it shows unknown actions, use the steps below before running it.
4. With the phone unlocked on Wi-Fi, run the shortcut once. Approve the expected actions. In SideStore, check that **both SideStore and Playdrop** have fresh expiry dates. In Playdrop, open **Settings → Set up Playdrop Care** and check the last run time.
5. In **Shortcuts → Automation → + → Time of Day**, choose a time you are usually home on Wi-Fi, select **Daily → Run Immediately → Next**, then choose **Playdrop Care**. If needed, choose **New Blank Automation → Run Shortcut → Playdrop Care**. Save it. [Apple’s automation guide](https://support.apple.com/guide/shortcuts/enable-or-disable-a-personal-automation-apd602971e63/ios) explains the permission settings.

Turn on **Warn after four missed days** in Playdrop’s setup screen for a backup reminder. The clock starts with the first successful Playdrop check. Check SideStore’s dates again after the first scheduled run. Free signing lasts [seven days](https://docs.sidestore.io/docs/faq).

## If Shortcuts shows unknown actions

iOS may give sideloaded apps different identifiers for each signing account. Use the personalized file from the person helping you, or tap **…** on the shortcut and replace any missing actions in this order. If you replace the Playdrop action, reselect its output in **both** steps 5 and 6 with **Select Variable**.

| Order | Action | Setting |
| --- | --- | --- |
| 1 | LocalDevVPN → Start LocalDevVPN | Or use Set VPN → Connect → LocalDevVPN |
| 2 | Wait | 5 seconds |
| 3 | SideStore → Refresh All Apps | Turn off Show When Run if offered |
| 4 | Playdrop → Prepare Playdrop Update | Produces an IPA only if required |
| 5 | If | Result of step 4 **has any value** |
| 6 | SideStore → Install IPA | Inside If, choose the result of step 4 as IPA File |
| 7 | End If | No Otherwise action needed |
| 8 | LocalDevVPN → Stop LocalDevVPN | Or use Set VPN → Disconnect → LocalDevVPN |

If you use another VPN, this can interrupt it. If an action stops with an error, disconnect LocalDevVPN manually if it remains on. Use a SideStore build with both actions. If **Install IPA** is missing, update through **My Apps** until that action is available.

## What happens each day

SideStore refreshes all active apps, including itself. Playdrop checks its GitHub release feed. A compatible downloader-only update uses the two tested Python packages from PyPI. Their SHA-256 checksums must match the published release and PyPI. If the downloader was already loaded, the new version starts with the next fresh app process. SideStore may still list a full IPA containing the same engine.

For an app change, Playdrop checks the IPA size and SHA-256 against the release feed before handing the file to SideStore. If installation fails, the next run checks the installed build again. Never delete Playdrop to update it. Deleting it removes the local library.

A check-in records the Playdrop check, not the outcome of a subsequent installation. iOS can request permission, foreground access or an unlock. If you get a warning, join Wi-Fi, open SideStore, check sign-in and pairing, then run Playdrop Care. An expired SideStore installation may need a computer again.

## Optional help from a Mac

In a local copy of the Playdrop source, double-click **Make Playdrop Care.command** on a Mac with Python 3 and Shortcuts. Use the recipient’s two values from **Playdrop → Settings → Set up Playdrop Care → Shortcut identifiers**. Accept the default SideStore bundle ID for a standard suffixed installation, or enter the actual one if different. The Mac uses Apple’s shortcut signing service and reveals a personalized file under **dist/Personal**. Send only that file privately. Never send a pairing file or password. If iOS still shows unknown actions, follow the table above.
