//==============================================================================
//
// File:		Inspector.h
//
// Purpose:		Manages the flow of the inspection system in the application.
//
//  Created by Allen Smith on 2/25/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

@class ObjectInspectionController;

NS_ASSUME_NONNULL_BEGIN

@interface Inspector : NSObject {

	__weak IBOutlet	NSPanel		*inspectorPanel;		//the main window.
	__weak 			NSString	*emptyInspectorTitle;	//window title for empty selection
	__weak 			NSView		*emptyInspectorView;	//content view used for invalid inspections
	__weak IBOutlet	NSTextField	*errorTextField;		//inside emptyInspectorView; use to explain the problem.
					NSSize		 panelMinSize;			//smallest content size set in the nib

	ObjectInspectionController	*currentInspector;		//controller for the loaded inspector.

	NSArray						*topLevelObjects;		//holds NIB objects

}

- (void) inspectObject:(nullable id) object;
- (void) inspectObjects:(nullable NSArray *) objects;
- (BOOL) loadInspectorForObject:(id) objectToInspect;
- (void) unloadInspector;
- (void) show:(nullable id) sender;

@end

NS_ASSUME_NONNULL_END
