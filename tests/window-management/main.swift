import AppKit

let top: CGFloat = 900
let above = WindowManager.display(CGRect(x: -1400, y: 900, width: 1400, height: 800),
                                  visible: CGRect(x: -1390, y: 945, width: 1390, height: 720), primaryTop: top)
precondition(above.frame == WindowRect(x: -1400, y: -800, width: 1400, height: 800))
precondition(above.work == WindowRect(x: -1390, y: -765, width: 1390, height: 720))
let below = WindowManager.display(CGRect(x: 100, y: -800, width: 1400, height: 800),
                                  visible: CGRect(x: 100, y: -760, width: 1400, height: 720), primaryTop: top)
precondition(below.work == WindowRect(x: 100, y: 940, width: 1400, height: 720))
print("AppKit to Accessibility work areas above and below the primary display passed")
