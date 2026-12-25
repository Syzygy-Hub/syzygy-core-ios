import Testing
@testable import SyzygyCore

@Suite("Navigation Tests")
struct RouterTests {

    struct TestRoute: Route, Sendable {
        let path: String
        var parameters: [String: String] = [:]
    }

    struct BlockingGuard: RouteGuard {
        let blockedPath: String
        func canNavigate(to route: any Route) -> Bool { route.path != blockedPath }
    }

    @Test func pushAndPop() {
        let router = Router()
        router.push(TestRoute(path: "/home"))
        router.push(TestRoute(path: "/settings"))
        #expect(router.stackDepth == 2)
        #expect(router.currentRoute?.path == "/settings")
        let popped = router.pop()
        #expect(popped?.path == "/settings")
        #expect(router.stackDepth == 1)
    }

    @Test func popEmptyReturnsNil() {
        let router = Router()
        #expect(router.pop() == nil)
        #expect(router.currentRoute == nil)
    }

    @Test func guardBlocksNavigation() {
        let router = Router()
        router.addGuard(BlockingGuard(blockedPath: "/admin"))
        #expect(router.push(TestRoute(path: "/home")) == true)
        #expect(router.push(TestRoute(path: "/admin")) == false)
        #expect(router.stackDepth == 1)
    }

    @Test func popToRoot() {
        let router = Router()
        router.push(TestRoute(path: "/a"))
        router.push(TestRoute(path: "/b"))
        router.push(TestRoute(path: "/c"))
        router.popToRoot()
        #expect(router.stackDepth == 1)
        #expect(router.currentRoute?.path == "/a")
    }

    // MARK: - ITEM 7: replace() test

    @Test func replaceWithReplacesTopRoute() {
        let router = Router()
        router.push(TestRoute(path: "/home"))
        let replaced = router.replace(with: TestRoute(path: "/dashboard"))
        #expect(replaced == true)
        #expect(router.stackDepth == 1)
        #expect(router.currentRoute?.path == "/dashboard")
    }

    @Test func replaceOnEmptyStackPushesRoute() {
        let router = Router()
        #expect(router.stackDepth == 0)
        let result = router.replace(with: TestRoute(path: "/first"))
        // replace() on an empty stack should push the route (stack depth becomes 1)
        #expect(result == true)
        #expect(router.stackDepth == 1)
        #expect(router.currentRoute?.path == "/first")
    }

    // router.replace-empty-pushes is covered above.

    struct ReentrantGuard: RouteGuard {
        let router: Router
        let depths: Box<[Int]>
        func canNavigate(to route: any Route) -> Bool {
            depths.mutate { $0.append(router.stackDepth) }
            return router.currentRoute?.path != "/locked"
        }
    }

    @Test(.timeLimit(.minutes(1))) func guardMayReadRouterState() {
        let router = Router()
        let depths = Box<[Int]>([])
        router.addGuard(ReentrantGuard(router: router, depths: depths))
        #expect(router.push(TestRoute(path: "/locked")))
        #expect(!router.push(TestRoute(path: "/next")))
        #expect(!router.replace(with: TestRoute(path: "/next")))
        #expect(depths.value == [0, 1, 1])
    }

    @Test func concurrentNavigationKeepsEveryPush() async {
        let router = Router()
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                group.addTask { router.push(TestRoute(path: "/concurrent/\(index)")) }
            }
        }
        #expect(router.stackDepth == 20)
    }
}
