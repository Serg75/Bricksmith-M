//==============================================================================
//
//  File:       LPubStepGroup.m
//  Package:    LDrawCore
//
//  Purpose:    The lines that mark out the steps of one page.
//
//              Line format:
//              0 !LPUB MULTI_STEP BEGIN
//              0 !LPUB MULTI_STEP DIVIDER
//              0 !LPUB MULTI_STEP END
//
//              A parsed line is written back as it was read.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawCore/LPubStepGroup.h>

#import <LDrawCore/LDrawKeywords.h>


@implementation LPubStepGroup


// MARK: - INITIALIZATION -


//---------- lpubCommandInstance: ------------------------------------[static]--
///
/// @abstract	Builds the command from the line's words, or nil if the
/// 			line is not this command.
///
/// 			Command syntax:
///				0 !LPUB MULTI_STEP BEGIN
///				0 !LPUB MULTI_STEP DIVIDER
///				0 !LPUB MULTI_STEP END
///
//------------------------------------------------------------------------------
+ (LPubCommand *) lpubCommandInstance:(NSArray<NSString *> *)parameters
{
	if (parameters.count != 2 || [parameters[0] isEqualToString:LPUB_MULTI_STEP] == NO) {
		return nil;
	}

	NSString			*keyword	= parameters[1];
	LPubStepGroupLine	 line		= LPubStepGroupLineBegin;

	if ([keyword isEqualToString:LPUB_CALLOUT_BEGIN]) {
		line = LPubStepGroupLineBegin;
	}
	else if ([keyword isEqualToString:LPUB_CALLOUT_DIVIDER]) {
		line = LPubStepGroupLineDivider;
	}
	else if ([keyword isEqualToString:LPUB_CALLOUT_END]) {
		line = LPubStepGroupLineEnd;
	}
	else {
		return nil;
	}

	LPubStepGroup *command = [LPubStepGroup new];

	command->_line = line;
	[command adoptCommandString:[parameters componentsJoinedByString:@" "]];

	return command;

}//end lpubCommandInstance:


//---------- stepGroupWithLine: --------------------------------------[static]--
+ (instancetype) stepGroupWithLine:(LPubStepGroupLine)line
{
	LPubStepGroup *command = [LPubStepGroup new];

	command->_line = line;
	[command adoptCommandString:[NSString stringWithFormat:@"%@ %@", LPUB_MULTI_STEP, [self keywordForLine:line]]];

	return command;

}//end stepGroupWithLine:


//---------- keywordForLine: -----------------------------------------[static]--
+ (NSString *) keywordForLine:(LPubStepGroupLine)line
{
	switch (line) {
		case LPubStepGroupLineBegin:	return LPUB_CALLOUT_BEGIN;
		case LPubStepGroupLineDivider:	return LPUB_CALLOUT_DIVIDER;
		case LPubStepGroupLineEnd:		return LPUB_CALLOUT_END;
	}

	return LPUB_CALLOUT_BEGIN;

}//end keywordForLine:


// MARK: - DISPLAY -


//========== browsingDescription ===============================================
///
/// @abstract	A short description of the line, shown to the user.
///
//==============================================================================
- (NSString *) browsingDescription
{
	return [NSString stringWithFormat:@"%@ [%@]", LPUB_MULTI_STEP, [LPubStepGroup keywordForLine:self.line]];

}//end browsingDescription


// MARK: - ACCESSORS -


//========== adoptPropertiesFromCommand: =======================================
///
/// @abstract	Takes the properties the parser derived from new text.
///
//==============================================================================
- (void) adoptPropertiesFromCommand:(LPubCommand *)command
{
	LPubStepGroup *other = (LPubStepGroup *)command;

	self->_line = other->_line;

}//end adoptPropertiesFromCommand:


@end
