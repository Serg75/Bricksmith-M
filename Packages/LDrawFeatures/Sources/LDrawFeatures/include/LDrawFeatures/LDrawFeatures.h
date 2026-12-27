//==============================================================================
//
//  File:       LDrawFeatures.h
//  Package:    LDrawFeatures
//
//  Purpose:    Umbrella header for the LDrawFeatures Swift Package.
//
//  Info:       Feature data layers reusable in an editing host:
//              LSynth, MLCad, related parts, part browser model, color-panel
//              packing, LSynth menu/inspector packing, LSynth runtime
//              (lsynthcp and selection prefs), tool mode, grid policy,
//              minifigure pose, spec, assembly, and saved settings, and
//              preferences schema.
//              Host chrome keys live in LDrawHostKeys.h.
//              Document-toolbar labels, donation nag, split-view geometry, and
//              LDraw/LSynth open-panel strings live in the host app.
//              Read-only hosts can omit this package.
//
//  Created by Sergey Slobodenyuk on 2026-05-26.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawFeatures/LDrawColorPanelModel.h>
#import <LDrawFeatures/LDrawGrid.h>
#import <LDrawFeatures/LDrawHostKeys.h>
#import <LDrawFeatures/LDrawLSynthPanelModel.h>
#import <LDrawFeatures/LDrawLSynthRuntime.h>
#import <LDrawFeatures/LDrawMinifigureAssembler.h>
#import <LDrawFeatures/LDrawMinifigureDefaults.h>
#import <LDrawFeatures/LDrawMinifigurePose.h>
#import <LDrawFeatures/LDrawMinifigureSpec.h>
#import <LDrawFeatures/LDrawMLCadIni.h>
#import <LDrawFeatures/LDrawPartBrowserModel.h>
#import <LDrawFeatures/LDrawPartLimitCheck.h>
#import <LDrawFeatures/LDrawPartLimitChecker.h>
#import <LDrawFeatures/LDrawPartLimitPresentation.h>
#import <LDrawFeatures/LDrawPartLimitSession.h>
#import <LDrawFeatures/LDrawPartListOrientations.h>
#import <LDrawFeatures/LDrawPartOverridePresentation.h>
#import <LDrawFeatures/LDrawPartReplacements.h>
#import <LDrawFeatures/LDrawPartUsage.h>
#import <LDrawFeatures/LDrawPreferences.h>
#import <LDrawFeatures/LDrawRelatedParts.h>
#import <LDrawFeatures/LDrawStepCallout.h>
#import <LDrawFeatures/LDrawStepCalloutArrangement.h>
#import <LDrawFeatures/LDrawStepCalloutBox.h>
#import <LDrawFeatures/LDrawStepCalloutStyle.h>
#import <LDrawFeatures/LDrawStepGroup.h>
#import <LDrawFeatures/LDrawStepGroupLayout.h>
#import <LDrawFeatures/LDrawStepGroupPlan.h>
#import <LDrawFeatures/LDrawStepGroupPresentation.h>
#import <LDrawFeatures/LDrawStepPageNumberStyle.h>
#import <LDrawFeatures/LDrawStepPageNumbers.h>
#import <LDrawFeatures/LDrawStepPageOrder.h>
#import <LDrawFeatures/LDrawStepPartList.h>
#import <LDrawFeatures/LDrawStepPartListEdit.h>
#import <LDrawFeatures/LDrawStepPartListLayout.h>
#import <LDrawFeatures/LDrawStepPartListModelBuilder.h>
#import <LDrawFeatures/LDrawStepPartListPageAnchor.h>
#import <LDrawFeatures/LDrawStepPartListPageFitter.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>
#import <LDrawFeatures/LDrawStepPartListPresentation.h>
#import <LDrawFeatures/LDrawStepPartListResizeTracker.h>
#import <LDrawFeatures/LDrawStepPartListStyle.h>
#import <LDrawFeatures/LDrawStepTurn.h>
#import <LDrawFeatures/LDrawToolMode.h>
#import <LDrawFeatures/LDrawUnmatchedParts.h>
#import <LDrawFeatures/LSynthConfiguration.h>
