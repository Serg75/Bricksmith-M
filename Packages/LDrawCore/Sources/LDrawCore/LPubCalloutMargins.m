//==============================================================================
//
//  File:       LPubCalloutMargins.m
//  Package:    LDrawCore
//
//  Purpose:    The room kept around a callout or something in it, around
//              a parts list or its counts, inside the page, or around the
//              page's number.
//
//              Line format:
//              0 !LPUB CALLOUT [ASSEM | PLI | STEP_NUMBER | INSTANCE_COUNT]
//                  MARGINS [GLOBAL|LOCAL] <x> <y>
//              0 !LPUB PLI [INSTANCE_COUNT] MARGINS [GLOBAL|LOCAL] <x> <y>
//              0 !LPUB PAGE [NUMBER] MARGINS [GLOBAL|LOCAL] <x> <y>
//
//              A parsed line is written back as it was read.
//
//  Created by Sergey Slobodenyuk on 2026-10-03.
//
//==============================================================================

#import <LDrawCore/LPubCalloutMargins.h>

#import <LDrawCore/LDrawKeywords.h>


/// LPub3D's margin when a file says nothing, in inches.
static const double DEFAULT_MARGIN = 0.05;


//========== PartNames() =======================================================
///
/// @abstract	The keyword of each thing inside a callout, a parts list or the
/// 			page, by its part.
///
//==============================================================================
static NSDictionary<NSNumber *, NSString *> *PartNames(void)
{
	return @{
		@(LPubCalloutPartAssembly):			LPUB_ASSEM,
		@(LPubCalloutPartPartsList):		LPUB_PLI,
		@(LPubCalloutPartStepNumber):		LPUB_CALLOUT_STEP_NUMBER,
		@(LPubCalloutPartInstanceCount):	LPUB_CALLOUT_INSTANCE_COUNT,
		@(LPubCalloutPartAnnotation):		LPUB_PLI_ANNOTATE,
		@(LPubCalloutPartPageNumber):		LPUB_PAGE_NUMBER,
	};

}//end PartNames


@implementation LPubCalloutMargins


// MARK: - INITIALIZATION -


//========== init ==============================================================
- (instancetype) init
{
	self = [super init];
	if (self) {
		self->_margins = V2MakeSize(DEFAULT_MARGIN, DEFAULT_MARGIN);
	}
	return self;

}//end init


//---------- lpubCommandInstance: ------------------------------------[static]--
///
/// @abstract	Builds the command from the line's words, or nil if the
/// 			line is not this command.
///
//------------------------------------------------------------------------------
+ (LPubCommand *) lpubCommandInstance:(NSArray<NSString *> *)parameters
{
	LPubStyleBranch branch = LPubStyleBranchCallout;

	if (parameters.count < 4) {
		return nil;
	}

	if ([parameters[0] isEqualToString:LPUB_MULTI_STEP]) {
		branch = LPubStyleBranchStepGroup;
	}
	else if ([LPubCommand getStyleBranch:&branch fromToken:parameters[0]] == NO) {
		return nil;
	}

	NSUInteger		index	= 1;
	LPubCalloutPart	part	= LPubCalloutPartBox;

	if ([self getPart:&part fromToken:parameters[index]]) {
		// A parts list has only its count inside it, a callout and a group
		// of steps have no annotation or page number, and a page has only
		// its number.
		if ((branch == LPubStyleBranchPartsList && part != LPubCalloutPartInstanceCount)
			|| ((branch == LPubStyleBranchCallout || branch == LPubStyleBranchStepGroup)
				&& (part == LPubCalloutPartAnnotation || part == LPubCalloutPartPageNumber))
			|| (branch == LPubStyleBranchPage && part != LPubCalloutPartPageNumber)) {
			return nil;
		}
		index += 1;
	}

	if ([parameters[index] isEqualToString:LPUB_CALLOUT_MARGINS] == NO) {
		return nil;
	}
	index += 1;

	LPubMetaScope	scope	= [LPubCommand scopeInParameters:parameters index:&index];
	double			x		= 0.0;
	double			y		= 0.0;

	// The two numbers are the last tokens, and there must be nothing after.
	if (index + 2 != parameters.count
		|| [LPubCommand getNumber:&x fromToken:parameters[index]] == NO
		|| [LPubCommand getNumber:&y fromToken:parameters[index + 1]] == NO) {
		return nil;
	}

	LPubCalloutMargins *command = [LPubCalloutMargins new];

	command->_branch	= branch;
	command->_scope		= scope;
	command->_part		= part;
	command->_margins	= V2MakeSize(x, y);
	[command adoptCommandString:[parameters componentsJoinedByString:@" "]];

	return command;

}//end lpubCommandInstance:


//---------- getPart:fromToken: --------------------------------------[static]--
+ (BOOL) getPart:(LPubCalloutPart *)outPart fromToken:(NSString *)token
{
	NSNumber *part = [[PartNames() allKeysForObject:token] firstObject];

	if (part == nil) {
		return NO;
	}

	*outPart = part.integerValue;
	return YES;

}//end getPart:fromToken:


//---------- nameForPart: --------------------------------------------[static]--
+ (nullable NSString *) nameForPart:(LPubCalloutPart)part
{
	return PartNames()[@(part)];

}//end nameForPart:


// MARK: - DISPLAY -


//========== browsingDescription ===============================================
///
/// @abstract	A short description of the line, shown to the user.
///
//==============================================================================
- (NSString *) browsingDescription
{
	NSString *branch	= [LPubCommand keywordForStyleBranch:self.branch];
	NSString *name		= [LPubCalloutMargins nameForPart:self.part];
	NSString *subject	= (name != nil) ? [NSString stringWithFormat:@"%@ %@", branch, name] : branch;

	return [NSString stringWithFormat:@"%@ %@ [%g %g]", subject, LPUB_CALLOUT_MARGINS,
			self.margins.width, self.margins.height];

}//end browsingDescription


// MARK: - ACCESSORS -


//========== adoptPropertiesFromCommand: =======================================
///
/// @abstract	Takes the properties the parser derived from new text.
///
//==============================================================================
- (void) adoptPropertiesFromCommand:(LPubCommand *)command
{
	LPubCalloutMargins *other = (LPubCalloutMargins *)command;

	self->_branch	= other->_branch;
	self->_scope	= other->_scope;
	self->_part		= other->_part;
	self->_margins	= other->_margins;

}//end adoptPropertiesFromCommand:


@end
