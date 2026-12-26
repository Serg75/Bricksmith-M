//==============================================================================
//
// File:		RotationPanelController.h
//
// Purpose:		Advanced rotation controls for doing relative rotations on
//				groups of parts.
//
//  Created by Allen Smith on 8/27/06.
//  Copyright 2006. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import <LDrawCore/MatrixMath.h>
#import <LDrawEditing/LDrawSelection.h>

#import "DialogPanel.h"

NS_ASSUME_NONNULL_BEGIN

@interface RotationPanelController : NSWindowController
{
	LDrawRotationMode	rotationMode;
	float				angleX;
	float				angleY;
	float				angleZ;
	float				fixedPointX;
	float				fixedPointY;
	float				fixedPointZ;

	__weak IBOutlet NSObjectController	*objectController;
}

//initialization
+ (id) rotationPanel;

//accessors
- (BOOL) enableFixedPointCoordinates;
- (Tuple3) angles;
- (Point3) fixedPoint;
- (LDrawRotationMode) rotationMode;

//Actions
- (IBAction) rotateButtonClicked:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END
