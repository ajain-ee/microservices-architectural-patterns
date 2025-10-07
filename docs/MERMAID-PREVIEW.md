# Viewing Mermaid Diagrams

The architecture diagrams in `ARCHITECTURE.md` use Mermaid syntax for beautiful, interactive diagrams.

## Online Viewers

### Option 1: GitHub (Recommended)
Simply view the files on GitHub - it renders Mermaid diagrams automatically!

### Option 2: Mermaid Live Editor
1. Copy the Mermaid code (between \`\`\`mermaid and \`\`\`)
2. Open https://mermaid.live/
3. Paste and view/edit interactively

### Option 3: VS Code Extension
1. Install "Markdown Preview Mermaid Support" extension
2. Open `ARCHITECTURE.md`
3. Press `Cmd+Shift+V` (Mac) or `Ctrl+Shift+V` (Windows/Linux)

## Export Options

### Export as PNG/SVG
1. Open diagram in https://mermaid.live/
2. Click "Actions" → "Export as PNG/SVG"

### Export as PDF
1. View in VS Code with Mermaid extension
2. Use "Markdown PDF" extension to export

## Mermaid Documentation

- Official Docs: https://mermaid.js.org/
- Syntax Reference: https://mermaid.js.org/intro/syntax-reference.html
- Examples: https://mermaid.js.org/ecosystem/integrations.html

## Diagram Types Used

- **Flowchart/Graph** - System architecture, tech stack
- **Sequence Diagram** - Request flow, interactions
- **State Diagram** - Circuit breaker states (can be added)

## Customization

Edit the diagrams in `ARCHITECTURE.md` using Mermaid syntax:
- Change colors with `style` commands
- Add/remove components
- Modify relationships
- Update labels

Example:
\`\`\`mermaid
graph TD
    A[Client] --> B[Gateway]
    B --> C[Service]
    style A fill:#4A90E2
\`\`\`
