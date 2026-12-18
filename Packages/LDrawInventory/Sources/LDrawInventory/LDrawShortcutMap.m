//==============================================================================
//
//  File:       LDrawShortcutMap.m
//  Package:    LDrawInventory
//
//  Purpose:    The parts an LDraw shortcut is made of, so an assembly and its
//              parts can be counted alike.
//
//  Created by Sergey Slobodenyuk on 2026-10-28.
//
//==============================================================================

#import <LDrawInventory/LDrawShortcutMap.h>

#import <fcntl.h>
#import <unistd.h>

#import <LDrawInventory/LDrawPartIdentity.h>

#import <LDrawCore/LDrawPaths.h>
#import <LDrawCore/LDrawUtilities.h>

// How much of a part the library map reads first. A header fits in it.
static const NSUInteger LibraryReadLength = 4096;


//========== Fields ============================================================
///
/// @abstract	The words of a line. A byte order mark counts as a space.
///
//==============================================================================
static NSArray<NSString *> *Fields(NSString *line)
{
	static NSCharacterSet	*spaces		= nil;
	static dispatch_once_t	 onceToken;
	NSMutableArray			*fields		= [NSMutableArray array];
	NSScanner				*scanner	= [NSScanner scannerWithString:line];
	NSString				*field		= nil;

	dispatch_once(&onceToken, ^{
		NSMutableCharacterSet *set = [NSMutableCharacterSet whitespaceCharacterSet];
		[set addCharactersInString:@"\uFEFF"];
		spaces = [set copy];
	});

	[scanner setCharactersToBeSkipped:spaces];
	while ([scanner scanUpToCharactersFromSet:spaces intoString:&field])
		[fields addObject:field];
	return fields;

}//end Fields


//========== FileStart =========================================================
///
/// @abstract	Up to length bytes from the start of the file, or nil when it
/// 			cannot be read. Plain calls, since NSFileHandle costs more than
/// 			the read for thousands of small files.
///
//==============================================================================
static NSData *FileStart(NSString *path, NSUInteger length)
{
	NSMutableData	*data	= [NSMutableData dataWithLength:length];
	int				 file	= open([path fileSystemRepresentation], O_RDONLY);
	NSUInteger		 count	= 0;
	ssize_t			 got	= 0;

	if (file < 0)
		return nil;

	while (count < length && (got = read(file, (char *)[data mutableBytes] + count, length - count)) > 0)
		count += (NSUInteger)got;
	close(file);

	if (got < 0)
		return nil;
	[data setLength:count];
	return data;

}//end FileStart


//========== MayHavePieces =====================================================
///
/// @abstract	Whether the text can be a shortcut or a moved part. Most parts
/// 			are neither, so their files are not read whole or line by line.
///
//==============================================================================
static BOOL MayHavePieces(NSString *text)
{
	const char *bytes = [text UTF8String];

	// Searched as bytes, which is many times faster than an NSString search.
	return		bytes != NULL
			&&	(strstr(bytes, "~Moved") != NULL || strcasestr(bytes, "shortcut") != NULL);
}


//========== PlacementInFields =================================================
///
/// @abstract	The placement a part line of at least 15 words gives:
/// 			1 color x y z a b c d e f g h i file
///
//==============================================================================
static Matrix4 PlacementInFields(NSArray<NSString *> *fields)
{
	Matrix4 placement = IdentityMatrix4;

	for (int axis = 0; axis < 3; axis++)
	{
		placement.element[3][axis] = [fields[2 + axis] doubleValue];

		// The file gives the matrix by rows for column vectors.
		for (int row = 0; row < 3; row++)
			placement.element[row][axis] = [fields[5 + 3 * axis + row] doubleValue];
	}
	return placement;

}//end PlacementInFields


@interface LDrawShortcutPiece ()

- (instancetype) initWithPartName:(NSString *)partName
						colorCode:(LDrawColorT)colorCode
						placement:(Matrix4)placement;

@end


@implementation LDrawShortcutPiece

//========== initWithPartName:colorCode:placement: =============================
//==============================================================================
- (instancetype) initWithPartName:(NSString *)partName
						colorCode:(LDrawColorT)colorCode
						placement:(Matrix4)placement
{
	self = [super init];
	if (self) {
		self->_partName		= [partName copy];
		self->_colorCode	= colorCode;
		self->_placement	= placement;
	}
	return self;
}


//========== colorCodeInAssemblyColor: =========================================
//==============================================================================
- (LDrawColorT) colorCodeInAssemblyColor:(LDrawColorT)assemblyColor
{
	return (self.colorCode == LDrawCurrentColor) ? assemblyColor : self.colorCode;
}


//========== description =======================================================
//==============================================================================
- (NSString *) description
{
	return [NSString stringWithFormat:@"%@ in %d", self.partName, (int)self.colorCode];
}

@end


@implementation LDrawShortcutMap
{
	NSString * _Nullable (^reader)(NSString *partName);
	NSMutableDictionary<NSString *, id>	*cache;		// part name → its pieces, or NSNull for none
	NSMutableSet<NSString *>			*present;	// parts the reader found
	NSMutableSet<NSString *>			*opening;	// shortcuts being read, so a loop ends
}


// MARK: - INITIALIZATION -


//========== initWithFileReader: ===============================================
//==============================================================================
- (instancetype) initWithFileReader:(NSString * _Nullable (^)(NSString *partName))fileReader
{
	self = [super init];
	if (self) {
		self->reader	= [fileReader copy];
		self->cache		= [NSMutableDictionary dictionary];
		self->present	= [NSMutableSet set];
		self->opening	= [NSMutableSet set];
	}
	return self;
}


//---------- libraryMapWithPartNames: --------------------------------[static]--
///
/// @abstract	Reads the start of each part. A shortcut or a moved part is read
/// 			whole; any other part only needs its header. The files of all
/// 			the parts are found at the first read.
///
//------------------------------------------------------------------------------
+ (instancetype) libraryMapWithPartNames:(NSSet<NSString *> *)partNames
{
	NSSet					*names	= [partNames copy];
	__block NSDictionary	*paths	= nil;

	return [[self alloc] initWithFileReader:^NSString *(NSString *partName) {
		NSString	*path	= nil;
		NSData		*start	= nil;
		NSString	*text	= nil;

		if (paths == nil)
			paths = [[LDrawPaths sharedPaths] pathsForPartNames:names];

		path	= paths[partName];
		start	= (path != nil) ? FileStart(path, LibraryReadLength) : nil;
		text	= (start != nil) ? [LDrawUtilities stringFromFileData:start] : nil;

		if ([start length] == LibraryReadLength && MayHavePieces(text))
			text = [LDrawUtilities stringFromFile:path];
		return text;
	}];

}//end libraryMapWithPartNames:


// MARK: - LOOKUPS -


//========== readPartsNamed: ===================================================
//==============================================================================
- (void) readPartsNamed:(NSSet<NSString *> *)partNames
{
	for (NSString *partName in partNames)
	{
		@autoreleasepool {
			[self piecesOfPartNamed:partName];
		}
	}
}


//========== piecesOfPartNamed: ================================================
//==============================================================================
- (NSArray<LDrawShortcutPiece *> *) piecesOfPartNamed:(NSString *)partName
{
	NSString	*name	= [LDrawPartIdentity libraryPartName:partName];
	id			 cached	= nil;
	NSString	*text	= nil;
	NSArray		*pieces	= nil;

	// A table built off the main thread asks too. The lock lets a shortcut
	// inside a shortcut be read on the same thread.
	@synchronized (self)
	{
		cached = (name != nil) ? self->cache[name] : [NSNull null];
		if (cached != nil)
			return (cached == [NSNull null]) ? nil : cached;
		if ([self->opening containsObject:name])
			return nil;

		[self->opening addObject:name];
		text = self->reader(name);
		if (text != nil && MayHavePieces(text))
			pieces = [self piecesInText:text];
		[self->opening removeObject:name];

		if (text != nil)
			[self->present addObject:name];

		self->cache[name] = pieces ?: [NSNull null];
		return pieces;
	}

}//end piecesOfPartNamed:


//========== hasPartNamed: =====================================================
//==============================================================================
- (BOOL) hasPartNamed:(NSString *)partName
{
	NSString *name = [LDrawPartIdentity libraryPartName:partName];

	if (name == nil)
		return NO;
	@synchronized (self)
	{
		[self piecesOfPartNamed:name];
		return [self->present containsObject:name];
	}
}


// MARK: - UTILITIES -


//========== piecesInText: =====================================================
///
/// @abstract	The pieces of a shortcut file, or of the shortcut a moved file
/// 			points at. Nil for any other file.
///
//==============================================================================
- (NSArray<LDrawShortcutPiece *> *) piecesInText:(NSString *)text
{
	__block BOOL		 isFirst		= YES;
	__block BOOL		 isMoved		= NO;
	__block BOOL		 isShortcut		= NO;
	NSMutableArray		*references		= [NSMutableArray array];
	NSMutableArray		*pieces			= [NSMutableArray array];

	[text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
		NSArray<NSString *> *fields = Fields(line);

		if ([fields count] == 0)
			return;

		if ([fields[0] isEqualToString:@"0"])
		{
			NSString *word	= ([fields count] >= 3) ? fields[1] : nil;
			NSString *next	= ([fields count] >= 3) ? fields[2] : nil;

			if (isFirst)
				isMoved = ([word isEqualToString:@"~Moved"] && [next isEqualToString:@"to"]);
			else if ([word isEqualToString:@"!LDRAW_ORG"])
				isShortcut = ([next rangeOfString:@"Shortcut" options:NSCaseInsensitiveSearch].location != NSNotFound);
		}
		else if (isMoved == NO && isShortcut == NO)
		{
			// The header is over without naming a shortcut.
			*stop = YES;
		}
		else if ([fields[0] isEqualToString:@"1"] && [fields count] >= 15)
		{
			NSScanner	*scanner	= [NSScanner scannerWithString:fields[1]];
			int			 color		= LDrawCurrentColor;
			NSArray		*words		= [fields subarrayWithRange:NSMakeRange(14, [fields count] - 14)];
			NSString	*file		= [words componentsJoinedByString:@" "];

			if ([scanner scanInt:&color] == NO || [scanner isAtEnd] == NO)
				color = LDrawCurrentColor;
			[references addObject:[[LDrawShortcutPiece alloc] initWithPartName:file
																	 colorCode:(LDrawColorT)color
																	 placement:PlacementInFields(fields)]];
		}
		isFirst = NO;
	}];

	if (isMoved == NO && isShortcut == NO)
		return nil;

	// A moved file places its new name, which may or may not be a shortcut.
	if (isMoved && isShortcut == NO && [references count] != 1)
		return nil;

	for (LDrawShortcutPiece *reference in references)
	{
		NSString	*name	= [LDrawPartIdentity libraryPartName:reference.partName];
		NSArray		*inner	= [self piecesOfPartNamed:reference.partName];

		if (inner == nil)
		{
			if (isMoved && isShortcut == NO)
				return nil;
			[pieces addObject:[[LDrawShortcutPiece alloc] initWithPartName:name
																 colorCode:reference.colorCode
																 placement:reference.placement]];
			continue;
		}

		for (LDrawShortcutPiece *piece in inner)
		{
			LDrawColorT	color		= [piece colorCodeInAssemblyColor:reference.colorCode];
			Matrix4		placement	= Matrix4Multiply(piece.placement, reference.placement);

			[pieces addObject:[[LDrawShortcutPiece alloc] initWithPartName:piece.partName
																 colorCode:color
																 placement:placement]];
		}
	}

	return ([pieces count] > 0) ? pieces : nil;

}//end piecesInText:

@end
