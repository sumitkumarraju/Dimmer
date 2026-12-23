# Display and keyboard controls

## Control your desk

Choose **Display settings** in the web app or **MacBook display** in the native app for brightness, blackout, True Tone, automatic brightness, Night Shift, warmth, resolution and refresh rate when supported. Blackout lowers brightness to zero. Tap Restore brightness or use the brightness-up key to recover.

- Move each slider to adjust real brightness. The MacBook and keyboard use macOS controls. The BenQ uses DDC/CI over its display cable. Enable DDC/CI in the monitor menu if needed. The monitor’s minimum brightness may still emit light.
- With two independent displays, the power icon asks before disconnecting a display from the macOS desktop. Windows can move. Tap **Reconnect** to reverse it. This requests a software disconnect. External monitor standby depends on the monitor, cable and any other active input. This does not cut mains power or switch inputs.
- The moon on the last display requests display sleep. **Sleep displays** sleeps all active displays. **Lights out** also turns the keyboard light off when available. **Wake** requests display wake and restores the keyboard level Dimmer remembered for Lights out. A sleeping Mac cannot receive the request. Use the Mac keyboard or trackpad to wake it locally. macOS may require login.
- The keyboard power button toggles the backlight independently. macOS automatic brightness, idle dimming and lid position still apply. Open the lid to use the internal screen and keyboard.
- If a display stays off, use **Restore displays** in the Mac menu bar or the phone’s ••• menu. Reopen the lid or reconnect the cable if macOS assigns the monitor a different identity. Restore can raise a zero-brightness internal panel to 35%.
- If discovery stalls, confirm both devices have Local Network permission and share a network that permits Bonjour. Guest Wi-Fi isolation or VPN settings can interfere.

## BenQ EW270Q menu

Open **Monitor menu** on the active BenQ card. The card appears only when the Mac detects the EW270Q.

- **Picture** offers color presets, brightness, contrast, sharpness and saturation.
- **Color** covers temperature, gamma and individual RGB gains. Some adjustments need User mode.
- **Audio** offers volume on the monitor’s 0–50 scale, mute and presets. In the optional native client, check the monitor and use **Name current preset** for an unnamed preset.
- **Input** offers USB-C, DisplayPort, HDMI and scaling. Changing the active source can sever the connection to the Mac. You may need the monitor joystick to switch back.
- **Learn** checks nine additional controls the monitor advertises. Select the first position on the monitor, tap **Record first position**, change only that setting with the joystick, then tap **Refresh** in the browser and **Compare**. In the native client, save and label the two positions if Dimmer detects the change. Try this with a setting that has no named control in Dimmer.
- **System** offers on-screen menu language and reads firmware and MCCS versions when available.

Use the refresh arrow after changing settings directly on the monitor. These controls depend on DDC/CI, mode and input. If the monitor rejects a write or does not report the requested value, the phone shows a warning. Some controls remain local to the monitor, including factory reset and OSD lock. BenQ-specific features such as eye care, HDMI CEC, VRR and blur reduction are unverified and may require the joystick. The [EW270Q manual](https://esupportdownload.benq.com/esupport/WORK%20%26%20ENTERTAINMENT%20DISPLAY/UserManual/EW270Q/EW270Q_UM_EN_251031095155.pdf#page=29) describes the physical menu and mode restrictions.

The menu is based on a DDC/CI capability response from the original EW270Q and [VCP definitions](https://www.ddcutil.com/vcpinfo_output/). The display reported real brightness, contrast, RGB gain, volume, mute and input values. The six menu pages were exercised in the iPhone simulator with simulated responses. The new menu writes, input switching and Learn function still require verification on the physical display. Some preset labels use conventional mappings and may differ on your firmware.
