//==============================================================================
//
//  File:       LDrawPartUsage.m
//  Package:    LDrawFeatures
//
//  Purpose:    Every part a model uses, in the order it is built.
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//
//==============================================================================

#import <LDrawFeatures/LDrawPartUsage.h>

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawPartLibrary.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LPubPliSubstitute.h>

#import "LDrawLPubRangeTracker.h"
#import "LDrawPartUsageInternal.h"
#import "LDrawStepPartListInternal.h"


@interface LDrawPartUsageCopy ()

@property (nonatomic, readwrite, nullable) LDrawLSynth *synthesized;

- (instancetype) initWithPartName:(NSString *)partName
						colorCode:(LDrawColorT)colorCode
							 kind:(LDrawPartUsageKind)kind
							parts:(NSArray<LDrawPart *> *)parts
						isCounted:(BOOL)isCounted;

@end


@implementation LDrawPartUsageCopy

//========== initWithPartName:colorCode:kind:parts:isCounted: ==================
//==============================================================================
- (instancetype) initWithPartName:(NSString *)partName
						colorCode:(LDrawColorT)colorCode
							 kind:(LDrawPartUsageKind)kind
							parts:(NSArray<LDrawPart *> *)parts
						isCounted:(BOOL)isCounted
{
	self = [super init];
	if (self) {
		self->_partName		= [partName copy];
		self->_colorCode	= colorCode;
		self->_kind			= kind;
		self->_parts		= [parts copy];
		self->_isCounted	= isCounted;
	}
	return self;
}


//========== isLEGOPart ========================================================
//==============================================================================
- (BOOL) isLEGOPart
{
	return		self.kind == LDrawPartUsageKindPart
			||	self.kind == LDrawPartUsageKindSubstitute
			||	self.kind == LDrawPartUsageKindMissing;
}


//========== description =======================================================
//==============================================================================
- (NSString *) description
{
	return [NSString stringWithFormat:@"<%@ %@ color %d kind %ld%@>", [self class], self.partName,
			(int)self.colorCode, (long)self.kind, self.isCounted ? @"" : @" not counted"];
}

@end


@interface LDrawPartUsage ()

@property (nonatomic, readwrite, copy) NSArray<LDrawPartUsageCopy *> *copies;

@end


@implementation LDrawPartUsage
{
	NSMutableArray<LDrawPartUsageCopy *>	*collected;
	NSHashTable<LDrawModel *>				*walkPath;		// models being walked, against a loop
	NSHashTable<LDrawModel *>				*walked;		// models walked or skipped at least once
	LDrawPartLibrary						*library;		// nil in a host with no catalog
	NSMapTable<LDrawModel *, NSNumber *>	*buildCounts;	// how many times each model is built
	NSMapTable<LDrawStep *, NSMutableArray<LDrawModel *> *>
											*firstBuilt;	// the models each step is the first to place
	NSMapTable<LDrawModel *, LDrawColor *>	*firstColors;	// the color each model is first placed in
	LDrawStep								*walkedStep;	// the step being walked, or nil
}


//---------- emptyUsage ----------------------------------------------[static]--
///
/// @abstract	A usage ready to walk.
///
//------------------------------------------------------------------------------
+ (instancetype) emptyUsage
{
	LDrawPartUsage *usage = [[self alloc] init];

	usage->collected	= [NSMutableArray array];
	usage->walkPath		= [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
	usage->walked		= [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
	usage->library		= [LDrawPartLibrary sharedPartLibraryIfRegistered];
	usage->buildCounts	= [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
												valueOptions:NSPointerFunctionsStrongMemory];
	usage->firstBuilt	= [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
												valueOptions:NSPointerFunctionsStrongMemory];
	usage->firstColors	= [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
												valueOptions:NSPointerFunctionsStrongMemory];
	return usage;

}//end emptyUsage


//---------- usageOfFile: --------------------------------------------[static]--
///
/// @abstract	The first model and what it places, then every model nothing
/// 			places.
///
//------------------------------------------------------------------------------
+ (instancetype) usageOfFile:(LDrawFile *)file
{
	LDrawPartUsage	*usage	= [self emptyUsage];
	LDrawModel		*first	= ([[file submodels] count] > 0) ? [file firstModel] : nil;

	if (first != nil)
		[usage walkModel:first inheritingColor:nil counted:YES];

	// Then the models the walk did not reach, those no model places first, so
	// a model placed only by one of them takes its color from it.
	NSHashTable<LDrawModel *> *placed = [usage modelsPlacedInFile:file];

	for (LDrawModel *model in [file submodels])
	{
		if ([usage->walked containsObject:model] == NO && [placed containsObject:model] == NO)
			[usage walkModel:model inheritingColor:nil counted:NO];
	}
	for (LDrawModel *model in [file submodels])
	{
		if ([usage->walked containsObject:model] == NO)
			[usage walkModel:model inheritingColor:nil counted:NO];
	}

	usage.copies = usage->collected;
	return usage;

}//end usageOfFile:


//---------- usageOfModel: -------------------------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) usageOfModel:(LDrawModel *)model
{
	LDrawPartUsage *usage = [self emptyUsage];

	[usage walkModel:model inheritingColor:nil counted:YES];
	usage.copies = usage->collected;
	return usage;

}//end usageOfModel:


// MARK: - WALKING -


//========== walkModel:inheritingColor:counted: ================================
///
/// @abstract	Every step of a model, with its parts in the main color taking
/// 			`inheritedColor`. A model already being walked further up is
/// 			skipped, so a file that places a model inside itself ends.
///
//==============================================================================
- (void) walkModel:(LDrawModel *)model inheritingColor:(LDrawColor *)inheritedColor counted:(BOOL)counted
{
	if ([self->walkPath containsObject:model])
		return;

	// A part bent along a path is one part. Its pieces are not parts.
	if ([LDrawStepPartList catalogPartNameOfModel:model] != nil)
		return;

	[self->walkPath addObject:model];
	[self->walked addObject:model];
	if (counted)
		[self noteBuildOfModel:model inColor:inheritedColor];

	for (LDrawStep *step in [model steps])
		[self walkStep:step inheritingColor:inheritedColor counted:counted];

	[self->walkPath removeObject:model];

}//end walkModel:inheritingColor:counted:


//========== walkStep:inheritingColor:counted: =================================
///
/// @abstract	The parts and hoses of one step. A part inside an IGN or SUB
/// 			range is left out, and a SUB range adds its substitute. A
/// 			submodel inside a PLI IGN range is still built, so it is walked.
/// 			So is one inside a SUB range that only shows an assembly.
///
//==============================================================================
- (void) walkStep:(LDrawStep *)step inheritingColor:(LDrawColor *)inheritedColor counted:(BOOL)counted
{
	LDrawLPubRangeTracker	*ranges	= [[LDrawLPubRangeTracker alloc] init];
	LDrawStep				*outer	= self->walkedStep;

	self->walkedStep = step;

	for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]])
	{
		LDrawLPubRange	*closed	= nil;
		LDrawPart		*part	= [directive isKindOfClass:[LDrawPart class]] ? (LDrawPart *)directive : nil;

		if ([ranges readBracket:directive closedRange:&closed])
		{
			if (closed != nil)
				[self addSubstituteOfRange:closed counted:counted];
			else if ([directive isKindOfClass:[LPubPliSubstitute class]])
				[self keepAssemblyPictureOffList:ranges.openRanges.lastObject];
			continue;
		}

		if (part != nil)
			[ranges notePart:part color:[LDrawStepPartList colorOfPart:part inheriting:inheritedColor]];

		if (ranges.isInsideRange)
		{
			if (part != nil && ranges.isOnlyOffList && [self placesAssembly:part])
				[self walkPart:part inheritingColor:inheritedColor counted:counted];
			else if (part != nil)
				[self skipModelPlacedBy:part];
			continue;
		}

		if ([directive isKindOfClass:[LDrawLSynth class]])
		{
			LDrawLSynth	*synthesized	= (LDrawLSynth *)directive;
			LDrawColor	*color			= [LDrawStepPartList colorOfPart:synthesized inheriting:inheritedColor];

			[self addCopyNamed:[[synthesized lsynthType] lowercaseString] ?: @""
						 color:[color colorCode]
						  kind:LDrawPartUsageKindSynthesized
						 parts:@[]
					   counted:counted];
			self->collected.lastObject.synthesized = synthesized;
		}
		else if (part != nil)
		{
			[self walkPart:part inheritingColor:inheritedColor counted:counted];
		}
	}

	for (LDrawLPubRange *range in ranges.openRanges)
		[self addSubstituteOfRange:range counted:counted];

	self->walkedStep = outer;

}//end walkStep:inheritingColor:counted:


//========== noteBuildOfModel:inColor: =========================================
///
/// @abstract	Counts one more build of a model. The first time, the step
/// 			being walked is noted as the one that first places it, and the
/// 			color as the one it is first placed in.
///
//==============================================================================
- (void) noteBuildOfModel:(LDrawModel *)model inColor:(nullable LDrawColor *)color
{
	NSUInteger count = [[self->buildCounts objectForKey:model] unsignedIntegerValue];

	[self->buildCounts setObject:@(count + 1) forKey:model];

	if (count == 0 && color != nil && [color colorCode] != LDrawCurrentColor)
		[self->firstColors setObject:color forKey:model];

	if (count == 0 && self->walkedStep != nil)
	{
		NSMutableArray<LDrawModel *> *models = [self->firstBuilt objectForKey:self->walkedStep];

		if (models == nil)
		{
			models = [NSMutableArray array];
			[self->firstBuilt setObject:models forKey:self->walkedStep];
		}
		[models addObject:model];
	}

}//end noteBuildOfModel:inColor:


//========== walkPart:inheritingColor:counted: =================================
///
/// @abstract	A part is a copy; a part that places a model of this file is
/// 			walked into.
///
//==============================================================================
- (void) walkPart:(LDrawPart *)part inheritingColor:(LDrawColor *)inheritedColor counted:(BOOL)counted
{
	LDrawColor	*color		= [LDrawStepPartList colorOfPart:part inheriting:inheritedColor];
	LDrawColorT	 colorCode	= (color != nil) ? [color colorCode] : LDrawCurrentColor;
	LDrawModel	*submodel	= [LDrawStepPartList submodelForPart:part library:self->library];
	NSString	*name		= [part referenceName];
	BOOL		 isMissing	= NO;

	if (submodel != nil && [LDrawStepPartList isPartLikeModel:submodel] == NO)
	{
		// A peer file's parts cannot be marked or changed from this file.
		if (submodel == [part referencedMPDSubmodel])
		{
			[self walkModel:submodel inheritingColor:color counted:counted];
		}
		else
		{
			[self addCopyNamed:name ?: @""
						 color:colorCode
						  kind:LDrawPartUsageKindPeerFile
						 parts:@[part]
					   counted:counted];
		}
		return;
	}

	// A part bent along a path counts as the catalog part it was made from.
	if (submodel != nil)
		name = [LDrawStepPartList catalogPartNameOfModel:submodel] ?: name;

	if ([name length] == 0 || [LDrawStepPartList isPrimitiveOrSubpartName:name library:self->library])
		return;

	// Asking whether a part is missing resolves it, which needs a catalog.
	isMissing = (submodel == nil && self->library != nil && [part partIsMissing]);

	[self addCopyNamed:name
				 color:colorCode
				  kind:isMissing ? LDrawPartUsageKindMissing : LDrawPartUsageKindPart
				 parts:@[part]
			   counted:counted];

}//end walkPart:inheritingColor:counted:


//========== placesAssembly: ===================================================
///
/// @abstract	Whether the part places a model of this file that is not really
/// 			a part.
///
//==============================================================================
- (BOOL) placesAssembly:(LDrawPart *)part
{
	LDrawModel *submodel = [part referencedMPDSubmodel];

	return submodel != nil && [LDrawStepPartList isPartLikeModel:submodel] == NO;
}


//========== keepAssemblyPictureOffList: =======================================
///
/// @abstract	A SUB range whose substitute is a model of this file that places
/// 			assemblies shows a built assembly, not a part. Such a range
/// 			works as a PLI IGN range: it adds no substitute, and the
/// 			assemblies inside it are walked.
///
//==============================================================================
- (void) keepAssemblyPictureOffList:(LDrawLPubRange *)range
{
	NSString	*name		= range.listedPartName;
	LDrawModel	*pictured	= (name != nil) ? [[range.substitute enclosingFile] modelWithName:name] : nil;

	if (pictured != nil && [self modelPlacesAssembly:pictured])
		range.substitute = nil;

}//end keepAssemblyPictureOffList:


//========== modelPlacesAssembly: ==============================================
///
/// @abstract	Whether a model places another model of its file that is not a
/// 			part. A hinge drawn as a model of its two halves places none.
///
//==============================================================================
- (BOOL) modelPlacesAssembly:(LDrawModel *)model
{
	for (LDrawStep *step in [model steps])
	{
		for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]])
		{
			LDrawPart *part = [directive isKindOfClass:[LDrawPart class]] ? (LDrawPart *)directive : nil;

			if (part != nil && [part referencedMPDSubmodel] != model && [self placesAssembly:part])
				return YES;
		}
	}
	return NO;

}//end modelPlacesAssembly:


//========== skipModelPlacedBy: ================================================
///
/// @abstract	A model placed inside a PART IGN or SUB range, and the models it
/// 			places, are not walked. Noting them as walked keeps the pass
/// 			over unplaced models from walking them either.
///
//==============================================================================
- (void) skipModelPlacedBy:(LDrawPart *)part
{
	LDrawModel *submodel = [LDrawStepPartList submodelForPart:part library:self->library];

	if (	submodel == nil
		||	[LDrawStepPartList isPartLikeModel:submodel]
		||	[self->walked containsObject:submodel] )
	{
		return;
	}

	[self->walked addObject:submodel];
	for (LDrawStep *step in [submodel steps])
	{
		for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]])
		{
			if ([directive isKindOfClass:[LDrawPart class]])
				[self skipModelPlacedBy:(LDrawPart *)directive];
		}
	}

}//end skipModelPlacedBy:


//========== modelsPlacedInFile: ===============================================
///
/// @abstract	The file's models that another of its models places.
///
//==============================================================================
- (NSHashTable<LDrawModel *> *) modelsPlacedInFile:(LDrawFile *)file
{
	NSHashTable<LDrawModel *> *placed = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];

	for (LDrawModel *model in [file submodels])
	{
		for (LDrawStep *step in [model steps])
		{
			for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]])
			{
				LDrawModel *submodel = nil;

				if ([directive isKindOfClass:[LDrawPart class]])
					submodel = [(LDrawPart *)directive referencedMPDSubmodel];
				if (submodel != nil && submodel != model)
					[placed addObject:submodel];
			}
		}
	}
	return placed;

}//end modelsPlacedInFile:


// MARK: - BUILDS -


//========== buildCountOfModel: ================================================
//==============================================================================
- (NSUInteger) buildCountOfModel:(LDrawModel *)model
{
	return [[self->buildCounts objectForKey:model] unsignedIntegerValue];
}


//========== modelsFirstBuiltInStep: ===========================================
//==============================================================================
- (NSArray<LDrawModel *> *) modelsFirstBuiltInStep:(LDrawStep *)step
{
	return [[self->firstBuilt objectForKey:step] copy] ?: @[];
}


//========== colorFirstBuiltInOfModel: =========================================
//==============================================================================
- (nullable LDrawColor *) colorFirstBuiltInOfModel:(LDrawModel *)model
{
	return [self->firstColors objectForKey:model];
}


// MARK: - COPIES -


//========== addSubstituteOfRange:counted: =====================================
///
/// @abstract	What a SUB range lists, standing for the parts inside it. An IGN
/// 			range, a SUB inside another range and a SUB that names no part
/// 			add nothing.
///
//==============================================================================
- (void) addSubstituteOfRange:(LDrawLPubRange *)range counted:(BOOL)counted
{
	NSString	*name		= range.listedPartName;
	NSString	*extension	= [name pathExtension];
	LDrawColorT	 colorCode	= (LDrawColorT)range.substitute.partColorCode;

	if (name == nil)
		return;

	// LPub3D takes "2429c01.ldr" for the library's "2429c01.dat".
	if ([extension isEqualToString:@"ldr"] || [extension isEqualToString:@"mpd"])
		name = [[name stringByDeletingPathExtension] stringByAppendingPathExtension:@"dat"];

	if (colorCode == LDrawColorBogus)
		colorCode = (range.firstColor != nil) ? [range.firstColor colorCode] : LDrawCurrentColor;

	[self addCopyNamed:name
				 color:colorCode
				  kind:LDrawPartUsageKindSubstitute
				 parts:range.enclosedParts
			   counted:counted];

}//end addSubstituteOfRange:counted:


//========== addCopyNamed:color:kind:parts:counted: ============================
//==============================================================================
- (void) addCopyNamed:(NSString *)name
				color:(LDrawColorT)colorCode
				 kind:(LDrawPartUsageKind)kind
				parts:(NSArray<LDrawPart *> *)parts
			  counted:(BOOL)counted
{
	[self->collected addObject:[[LDrawPartUsageCopy alloc] initWithPartName:name
																  colorCode:colorCode
																	   kind:kind
																	  parts:parts
																  isCounted:counted]];
}

@end
