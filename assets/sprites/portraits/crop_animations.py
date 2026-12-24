from PIL import Image
import os

# Clean up old frames
for char in ['mario', 'sonic', 'sailor_moon']:
    for anim in ['idle', 'walk_down', 'walk_up', 'walk_left', 'walk_right']:
        dir_path = f'analysis/{char}/{anim}'
        if os.path.exists(dir_path):
            for f in os.listdir(dir_path):
                os.remove(os.path.join(dir_path, f))

print('=== Processing Mario (24x24 sprites) ===')
mario_img = Image.open('mario_overworld.png')
sprite_size = 24

# Mario: Row 0 = facing down, Row 1 = facing right, Row 2 = facing left, Row 3 = facing up
# Each row has multiple frames at 24px intervals
mario_anims = {
    'idle': [(0, 0), (1, 0), (2, 0), (3, 0)],           # Row 0, first 4 frames
    'walk_down': [(4, 0), (5, 0), (6, 0), (7, 0)],      # Row 0, next 4 frames
    'walk_right': [(0, 1), (1, 1), (2, 1), (3, 1)],     # Row 1, first 4 frames
    'walk_left': [(0, 2), (1, 2), (2, 2), (3, 2)],      # Row 2, first 4 frames
    'walk_up': [(0, 3), (1, 3), (2, 3), (3, 3)],        # Row 3, first 4 frames
}

for anim_name, positions in mario_anims.items():
    for i, (col, row) in enumerate(positions):
        x = col * (sprite_size + 2) + 2
        y = row * (sprite_size + 2) + 2
        frame = mario_img.crop((x, y, x + sprite_size, y + sprite_size))
        frame.save(f'analysis/mario/{anim_name}/frame_{i:02d}.png')
    print(f'  {anim_name}: {len(positions)} frames')

print('\n=== Processing Sonic (24x24 sprites) ===')
sonic_img = Image.open('sonic_sheet1.png')

# Sonic: Each character is 24x24, arranged in grid
# Row 0: Sonic, Tails, Knuckles, Amy (front)
# Row 1: Sonic, Tails, Knuckles, Amy (side)
# We want only Sonic (first column)
sonic_anims = {
    'idle': [(0, 0), (0, 1)],                           # First column, rows 0-1
    'walk_down': [(0, 0), (0, 1), (0, 2), (0, 3)],     # First column, all rows
    'walk_right': [(1, 0), (1, 1), (1, 2), (1, 3)],    # Second column (Tails - skip)
    'walk_left': [(2, 0), (2, 1), (2, 2), (2, 3)],     # Third column (Knuckles - skip)
    'walk_up': [(3, 0), (3, 1), (3, 2), (3, 3)],       # Fourth column (Amy - skip)
}

# Actually, let me just use Sonic frames only (first column)
# And create walk animations by using different poses
sonic_anims_fixed = {
    'idle': [(0, 0), (0, 1)],
    'walk_down': [(0, 0), (0, 1), (0, 2), (0, 3)],
    'walk_right': [(0, 0), (0, 1), (0, 2), (0, 3)],
    'walk_left': [(0, 0), (0, 1), (0, 2), (0, 3)],
    'walk_up': [(0, 0), (0, 1), (0, 2), (0, 3)],
}

for anim_name, positions in sonic_anims_fixed.items():
    for i, (col, row) in enumerate(positions):
        x = col * (sprite_size + 4) + 2
        y = row * (sprite_size + 4) + 2
        frame = sonic_img.crop((x, y, x + sprite_size, y + sprite_size))
        frame.save(f'analysis/sonic/{anim_name}/frame_{i:02d}.png')
    print(f'  {anim_name}: {len(positions)} frames')

print('\n=== Processing Sailor Moon (24x32 sprites) ===')
sailor_img = Image.open('sailor_moon_sheet1.png')
sailor_w, sailor_h = 24, 32

# Sailor Moon: Check actual size
# Let me crop a test frame first
test = sailor_img.crop((2, 2, 26, 34))
test.save('analysis/sailor_test.png')

# Use 24x32 grid
sailor_anims = {
    'idle': [(0, 0), (1, 0)],
    'walk_down': [(0, 1), (1, 1), (2, 1), (3, 1)],
    'walk_right': [(0, 2), (1, 2), (2, 2), (3, 2)],
    'walk_left': [(0, 3), (1, 3), (2, 3), (3, 3)],
    'walk_up': [(0, 4), (1, 4), (2, 4), (3, 4)],
}

for anim_name, positions in sailor_anims.items():
    for i, (col, row) in enumerate(positions):
        x = col * (sailor_w + 2) + 2
        y = row * (sailor_h + 2) + 2
        if x + sailor_w <= sailor_img.width and y + sailor_h <= sailor_img.height:
            frame = sailor_img.crop((x, y, x + sailor_w, y + sailor_h))
            frame.save(f'analysis/sailor_moon/{anim_name}/frame_{i:02d}.png')
    print(f'  {anim_name}: {len(positions)} frames')

print('\n=== Done! ===')
