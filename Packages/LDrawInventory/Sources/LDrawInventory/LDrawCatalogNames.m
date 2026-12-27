//==============================================================================
//
//  File:       LDrawCatalogNames.m
//  Package:    LDrawInventory
//
//  Purpose:    What Rebrickable and LEGO call Rebrickable's parts and colors.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawInventory/LDrawCatalogNames.h>

#import <LDrawInventory/LDrawInventoryJSON.h>

static NSString * const VersionKey			= @"version";
static NSString * const StampKey			= @"stamp";
static NSString * const PartNamesKey		= @"partNames";
static NSString * const DesignNumbersKey	= @"designNumbers";
static NSString * const ColorNamesKey		= @"colorNames";
static NSString * const LEGOColorNamesKey	= @"legoColorNames";


//========== ReadTexts =========================================================
///
/// @abstract	The entries of a JSON dictionary whose values are texts.
///
//==============================================================================
static NSDictionary<NSString *, NSString *> *ReadTexts(id object)
{
	NSDictionary		*texts	= LDrawJSONDictionary(object);
	NSMutableDictionary	*read	= [NSMutableDictionary dictionaryWithCapacity:[texts count]];

	[texts enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
		if (LDrawJSONString(key) != nil && LDrawJSONString(value) != nil)
			read[key] = value;
	}];
	return read;
}


//========== ReadColorTexts ====================================================
///
/// @abstract	The same, keyed by color id. JSON keys are strings.
///
//==============================================================================
static NSDictionary<NSNumber *, NSString *> *ReadColorTexts(id object)
{
	NSMutableDictionary *read = [NSMutableDictionary dictionary];

	[ReadTexts(object) enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
		NSInteger colorID = LDrawJSONInteger(key, -1);

		if (colorID >= 0)
			read[@(colorID)] = value;
	}];
	return read;
}


//========== ColorTextsObject ==================================================
///
/// @abstract	Names by color id as a JSON dictionary.
///
//==============================================================================
static NSDictionary<NSString *, NSString *> *ColorTextsObject(NSDictionary<NSNumber *, NSString *> *texts)
{
	NSMutableDictionary *object = [NSMutableDictionary dictionaryWithCapacity:[texts count]];

	[texts enumerateKeysAndObjectsUsingBlock:^(NSNumber *colorID, NSString *text, BOOL *stop) {
		object[[colorID stringValue]] = text;
	}];
	return object;
}


@implementation LDrawCatalogNames
{
	NSDictionary<NSString *, NSString *>	*partNames;
	NSDictionary<NSString *, NSString *>	*designNumbers;
	NSDictionary<NSNumber *, NSString *>	*colorNames;
	NSDictionary<NSNumber *, NSString *>	*legoColorNames;
}


// MARK: - INITIALIZATION -


//========== initWithPartNames:... =============================================
//==============================================================================
- (instancetype) initWithPartNames:(NSDictionary<NSString *, NSString *> *)names
					 designNumbers:(NSDictionary<NSString *, NSString *> *)designs
						colorNames:(NSDictionary<NSNumber *, NSString *> *)colors
					legoColorNames:(NSDictionary<NSNumber *, NSString *> *)legoColors
							 stamp:(NSString *)stamp
{
	self = [super init];
	if (self) {
		self->partNames			= [names copy];
		self->designNumbers		= [designs copy];
		self->colorNames		= [colors copy];
		self->legoColorNames	= [legoColors copy];
		self->_stamp			= [stamp copy];
	}
	return self;
}


//---------- catalogNamesWithDictionary: -----------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) catalogNamesWithDictionary:(NSDictionary<NSString *, id> *)dictionary
{
	if (LDrawJSONDictionary(dictionary[PartNamesKey]) == nil)
		return nil;

	return [[self alloc] initWithPartNames:ReadTexts(dictionary[PartNamesKey])
							 designNumbers:ReadTexts(dictionary[DesignNumbersKey])
								colorNames:ReadColorTexts(dictionary[ColorNamesKey])
							legoColorNames:ReadColorTexts(dictionary[LEGOColorNamesKey])
									 stamp:LDrawJSONString(dictionary[StampKey])];
}


// MARK: - ACCESSORS -


//========== partCount =========================================================
//==============================================================================
- (NSUInteger) partCount
{
	return [self->partNames count];
}


//========== partNameForPartNumber: ============================================
//==============================================================================
- (NSString *) partNameForPartNumber:(NSString *)partNumber
{
	return self->partNames[partNumber];
}


//========== designNumberForPartNumber: ========================================
//==============================================================================
- (NSString *) designNumberForPartNumber:(NSString *)partNumber
{
	return self->designNumbers[partNumber];
}


//========== colorNameForColorID: ==============================================
//==============================================================================
- (NSString *) colorNameForColorID:(NSInteger)colorID
{
	return self->colorNames[@(colorID)];
}


//========== legoColorNameForColorID: ==========================================
//==============================================================================
- (NSString *) legoColorNameForColorID:(NSInteger)colorID
{
	return self->legoColorNames[@(colorID)];
}


//========== dictionaryRepresentation ==========================================
//==============================================================================
- (NSDictionary<NSString *, id> *) dictionaryRepresentation
{
	NSMutableDictionary *file = [NSMutableDictionary dictionary];

	file[VersionKey]		= @(LDrawInventoryFileVersion);
	file[PartNamesKey]		= self->partNames;
	file[DesignNumbersKey]	= self->designNumbers;
	file[ColorNamesKey]		= ColorTextsObject(self->colorNames);
	file[LEGOColorNamesKey]	= ColorTextsObject(self->legoColorNames);
	file[StampKey]			= self.stamp;
	return file;
}

@end
