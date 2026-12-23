#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
int keyLight(void);
BOOL setKeyLight(int percent);
int panelLight(CGDirectDisplayID screen);
BOOL setPanelLight(CGDirectDisplayID screen, int percent);
BOOL canSwitch(void);
BOOL switchPanel(CGDirectDisplayID screen, BOOL enabled);
int readColorControl(CGDirectDisplayID screen,int option);
BOOL setColorControl(CGDirectDisplayID screen,int option,int value);
