//==============================================================================
//
//  File:       LDrawExportNumbers.m
//  Package:    LDrawInventory
//
//  Purpose:    The numbers shops use for Rebrickable's parts and colors.
//
//  Created by Sergey Slobodenyuk on 2026-12-18.
//
//==============================================================================

#import <LDrawInventory/LDrawExportNumbers.h>

#import <LDrawInventory/LDrawInventoryJSON.h>

const NSInteger LDrawExportColorNone = -1;

static NSString * const VersionKey			= @"version";
static NSString * const DateKey				= @"date";
static NSString * const PartsKey			= @"bricklinkParts";
static NSString * const ColorsKey			= @"bricklinkColors";
static NSString * const ColorNamesKey		= @"bricklinkColorNames";
static NSString * const ElementsKey			= @"elements";


@implementation LDrawExportNumbers
{
	NSDictionary<NSString *, NSString *>							*parts;
	NSDictionary<NSNumber *, NSNumber *>							*colors;
	NSDictionary<NSNumber *, NSString *>							*colorNames;
	NSDictionary<NSString *, NSDictionary<NSNumber *, NSString *> *>	*elements;
}


// MARK: - INITIALIZATION -


//========== initWithBrickLinkParts:... ========================================
//==============================================================================
- (instancetype) initWithBrickLinkParts:(NSDictionary<NSString *, NSString *> *)bricklinkParts
						bricklinkColors:(NSDictionary<NSNumber *, NSNumber *> *)bricklinkColors
					bricklinkColorNames:(NSDictionary<NSNumber *, NSString *> *)bricklinkColorNames
							   elements:(NSDictionary<NSString *, NSDictionary<NSNumber *, NSString *> *> *)elementIDs
								   date:(NSDate *)date
{
	self = [super init];
	if (self) {
		self->parts			= [bricklinkParts copy];
		self->colors		= [bricklinkColors copy];
		self->colorNames	= [bricklinkColorNames copy];
		self->elements		= [elementIDs copy];
		self->_date			= [date copy];
	}
	return self;
}


//---------- exportNumbersWithDictionary: ----------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) exportNumbersWithDictionary:(NSDictionary<NSString *, id> *)dictionary
{
	NSDictionary		*partsObject	= LDrawJSONDictionary(dictionary[PartsKey]);
	NSDictionary		*colorsObject	= LDrawJSONDictionary(dictionary[ColorsKey]);
	NSDictionary		*namesObject	= LDrawJSONDictionary(dictionary[ColorNamesKey]);
	NSDictionary		*elementsObject	= LDrawJSONDictionary(dictionary[ElementsKey]);
	NSMutableDictionary	*readParts		= [NSMutableDictionary dictionary];
	NSMutableDictionary	*readColors		= [NSMutableDictionary dictionary];
	NSMutableDictionary	*readNames		= [NSMutableDictionary dictionary];
	NSMutableDictionary	*readElements	= [NSMutableDictionary dictionary];

	if (partsObject == nil)
		return nil;

	for (id part in partsObject)
	{
		if (LDrawJSONString(part) != nil && LDrawJSONString(partsObject[part]) != nil)
			readParts[part] = partsObject[part];
	}
	for (id key in colorsObject)
	{
		NSInteger colorID	= LDrawJSONInteger(key, LDrawExportColorNone);
		NSInteger linked	= LDrawJSONInteger(colorsObject[key], LDrawExportColorNone);

		if (colorID >= 0 && linked >= 0)
			readColors[@(colorID)] = @(linked);
	}
	for (id key in namesObject)
	{
		NSInteger colorID = LDrawJSONInteger(key, LDrawExportColorNone);

		if (colorID >= 0 && LDrawJSONString(namesObject[key]) != nil)
			readNames[@(colorID)] = namesObject[key];
	}
	for (id part in elementsObject)
	{
		NSDictionary		*byColor	= LDrawJSONDictionary(elementsObject[part]);
		NSMutableDictionary	*read		= [NSMutableDictionary dictionary];

		if (LDrawJSONString(part) == nil)
			continue;
		for (id key in byColor)
		{
			NSInteger colorID = LDrawJSONInteger(key, LDrawExportColorNone);

			if (colorID >= 0 && LDrawJSONString(byColor[key]) != nil)
				read[@(colorID)] = byColor[key];
		}
		if ([read count] > 0)
			readElements[part] = read;
	}

	return [[self alloc] initWithBrickLinkParts:readParts
								bricklinkColors:readColors
							bricklinkColorNames:readNames
									   elements:readElements
										   date:LDrawJSONDate(dictionary[DateKey])];

}//end exportNumbersWithDictionary:


// MARK: - ACCESSORS -


//========== bricklinkPartCount ================================================
//==============================================================================
- (NSUInteger) bricklinkPartCount
{
	return [self->parts count];
}


//========== elementPartCount ==================================================
//==============================================================================
- (NSUInteger) elementPartCount
{
	return [self->elements count];
}


//========== bricklinkPartNumberForPartNumber: =================================
//==============================================================================
- (NSString *) bricklinkPartNumberForPartNumber:(NSString *)partNumber
{
	return self->parts[partNumber];
}


//========== bricklinkColorIDForColorID: =======================================
//==============================================================================
- (NSInteger) bricklinkColorIDForColorID:(NSInteger)colorID
{
	NSNumber *linked = self->colors[@(colorID)];
	return (linked != nil) ? [linked integerValue] : LDrawExportColorNone;
}


//========== bricklinkColorNameForColorID: =====================================
//==============================================================================
- (NSString *) bricklinkColorNameForColorID:(NSInteger)colorID
{
	return self->colorNames[@(colorID)];
}


//========== elementIDForPartNumber:colorID: ===================================
//==============================================================================
- (NSString *) elementIDForPartNumber:(NSString *)partNumber colorID:(NSInteger)colorID
{
	return self->elements[partNumber][@(colorID)];
}


//========== dictionaryRepresentation ==========================================
///
/// @abstract	JSON keys are strings, so color ids are written as text.
///
//==============================================================================
- (NSDictionary<NSString *, id> *) dictionaryRepresentation
{
	NSMutableDictionary	*file			= [NSMutableDictionary dictionary];
	NSMutableDictionary	*colorsOut		= [NSMutableDictionary dictionary];
	NSMutableDictionary	*namesOut		= [NSMutableDictionary dictionary];
	NSMutableDictionary	*elementsOut	= [NSMutableDictionary dictionary];

	[self->colors enumerateKeysAndObjectsUsingBlock:^(NSNumber *colorID, NSNumber *linked, BOOL *stop) {
		colorsOut[[colorID stringValue]] = linked;
	}];
	[self->colorNames enumerateKeysAndObjectsUsingBlock:^(NSNumber *colorID, NSString *name, BOOL *stop) {
		namesOut[[colorID stringValue]] = name;
	}];
	[self->elements enumerateKeysAndObjectsUsingBlock:^(NSString *part, NSDictionary *byColor, BOOL *stop) {
		NSMutableDictionary *out = [NSMutableDictionary dictionary];

		[byColor enumerateKeysAndObjectsUsingBlock:^(NSNumber *colorID, NSString *element, BOOL *innerStop) {
			out[[colorID stringValue]] = element;
		}];
		elementsOut[part] = out;
	}];

	file[VersionKey]	= @(LDrawInventoryFileVersion);
	file[PartsKey]		= self->parts;
	file[ColorsKey]		= colorsOut;
	file[ColorNamesKey]	= namesOut;
	file[ElementsKey]	= elementsOut;
	if (self.date != nil)
		file[DateKey] = LDrawJSONStringFromDate(self.date);
	return file;

}//end dictionaryRepresentation

@end
