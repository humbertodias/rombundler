/* vita-elf-create writes the SCE import table at the end of the first
 * load segment. A large static core leaves that segment within one page of
 * the next, and the tool aborts with "segment 1 overlaps". This hole keeps
 * the writable segment far enough ahead for that table. */
SECTIONS
{
  . = . + 0x10000;
}
INSERT BEFORE .init_array;
