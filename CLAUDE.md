# Bricksmith

## Code comments

Keep comments short, in simple English.

- Say what the code does or when it runs, in one or two short sentences. One line is best.
- Add a short "why" only when the code would look wrong or pointless without it: a guard that
  isn't obvious, an order that matters, or a rule that prevents data loss.
- No history ("used to…"), bug stories, long examples, or links to other files and tests. Put
  those in the commit message or `docs/`.
- Use simple words and short sentences. No jargon, metaphors, or *italic*/**bold** emphasis.
- Don't write comments that only repeat the code or the test name.

## Code layout

- In a multi-line Objective-C call or method declaration, line up the colons of the following
  lines under the first colon. For a nested call, line up under the inner call's first colon.
- Indent Objective-C, C and shader code with tabs (width 4), then spaces to reach the exact column.
  Indent Swift with 4 spaces.
- After a rename, check the alignment of every call that uses the renamed name.
- Keep lines under about 120 columns. Move a long argument into a local rather than let a line run
  on.

## Objective-C style

New files follow these rules. In an older file, follow what the file already does, and convert it
only when you rewrite most of it.

- Mark sections with `// MARK: - NAME -`, not `#pragma mark`.
- Give each method a banner 80 columns wide: a line with its name, the doc comment, then a line
  of `=`.
- Write doc comments with `///` and `@abstract`. Add `@discussion` when there is more to say.
- Write a method as `- (type) name:(type)argument`, with a space after the return type.
- The braces of a method or function go on their own lines. The opening brace of `if`, `for`,
  `while` and `switch` stays on the same line, and `else` starts a new line after the closing
  brace.
- Put a space after `if`, `for`, `while` and `switch`.
- End a method with `}//end name` only when it is longer than about 40 lines. Shorter methods
  close with a plain brace.

```objc
// MARK: - LOOKUP -

//========== limitForPart: =====================================================
///
/// @abstract	The most copies of a part the model may use, or 0 for no limit.
///
//==============================================================================
- (NSInteger) limitForPart:(NSString *)name
{
	if (name == nil) {
		return 0;
	}
	else {
		return [self.limits[name] integerValue];
	}
}
```

## Spelling

Use American English in names, comments, strings, tests and docs: color, center, gray,
behavior, -ize, -ized. Keep keywords a file format defines as they are, such as LDraw's `!COLOUR`.
