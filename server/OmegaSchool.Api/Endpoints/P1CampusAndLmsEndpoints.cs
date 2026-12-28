using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Hostel;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Inventory;
using OmegaSchool.Domain.Library;
using OmegaSchool.Domain.Lms;
using OmegaSchool.Domain.Transport;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record CreateLibraryTitleRequest(string Isbn, string Title, string Author, string Category = "General", string? Publisher = null);
public sealed record CreateLibraryCopyRequest(Guid TitleId, string Barcode, string? ShelfLocation = null);
public sealed record IssueLoanRequest(Guid CopyId, Guid? StudentId, Guid? EmployeeId, DateOnly DueDate);
public sealed record ReturnLoanRequest(decimal FinePerDay = 5m, string Condition = "Good");

public sealed record CreateRouteRequest(string Code, string Name, decimal MonthlyFee);
public sealed record CreateVehicleRequest(string RegistrationNumber, int SeatCapacity, string? DriverName = null, string? DriverPhone = null, Guid? RouteId = null);
public sealed record CreateTransportAssignmentRequest(Guid StudentId, Guid VehicleId, Guid RouteId, Guid? StopId = null);

public sealed record CreateInventoryItemRequest(string Sku, string Name, string Unit, decimal UnitCost, decimal ReorderLevel = 5);
public sealed record CreateStockMovementRequest(Guid ItemId, StockMovementType MovementType, decimal Quantity, string? Reason = null);
public sealed record CreatePurchaseRequestDto(Guid ItemId, decimal RequestedQuantity, string Reason);

public sealed record CreateBuildingRequest(string Name, string GenderCategory = "Mixed");
public sealed record CreateHostelRoomRequest(Guid BuildingId, string RoomNumber, int BedCapacity, decimal MonthlyFee);
public sealed record CreateHostelAllocationRequest(Guid RoomId, Guid StudentId, int BedNumber);

public sealed record CreateAssignmentRequest(Guid SectionId, Guid SubjectId, string Title, string Description, DateOnly DueDate, decimal MaxScore = 100m, Guid? AttachmentId = null);
public sealed record SubmitAssignmentRequest(Guid StudentId, string ResponseText, Guid? AttachmentId = null);
public sealed record GradeSubmissionRequest(decimal Score, string? Feedback = null);

public static class P1CampusAndLmsEndpoints
{
    public static void MapP1CampusAndLmsEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // LIB: Library titles, barcode copies, issue/return with overdue fine
        api.MapGet("/campus/students", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian, RoleNames.TransportClerk))
                throw DomainException.Forbidden();
            return Results.Ok(await db.Students.AsNoTracking().Where(s => s.SchoolId == current.SchoolId && s.Status == StudentStatus.Active)
                .OrderBy(s => s.FullName).Select(s => new { s.Id, s.FullName, s.AdmissionNumber }).ToListAsync());
        });

        api.MapGet("/transport/assignments", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.TransportAssignments.AsNoTracking().Where(a => a.SchoolId == current.SchoolId && a.IsActive).ToListAsync());
        });

        api.MapPost("/transport/assignments/{id:guid}/end", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk))
                throw DomainException.Forbidden();
            var assignment = await db.TransportAssignments.SingleOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId && a.IsActive)
                ?? throw DomainException.NotFound("TransportAssignment", id);
            assignment.IsActive = false;
            assignment.EndDate = await db.SchoolDateAsync(current.SchoolId);
            assignment.UpdatedBy = current.UserId;
            await db.SaveChangesAsync();
            return Results.Ok(assignment);
        });

        api.MapGet("/inventory/purchase-requests", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.PurchaseRequests.AsNoTracking().Where(a => a.SchoolId == current.SchoolId)
                .OrderByDescending(a => a.CreatedAtUtc).ToListAsync());
        });

        api.MapGet("/hostel/allocations", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.HostelAllocations.AsNoTracking().Where(a => a.SchoolId == current.SchoolId && a.IsActive).ToListAsync());
        });

        api.MapGet("/library/titles", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.LibraryTitles.AsNoTracking().Include(t => t.Copies)
                .Where(t => t.SchoolId == current.SchoolId).OrderBy(t => t.Title).ToListAsync()));

        api.MapPost("/library/titles", async (CreateLibraryTitleRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            var title = new LibraryTitle
            {
                SchoolId = current.SchoolId,
                Isbn = req.Isbn.Trim(),
                Title = req.Title.Trim(),
                Author = req.Author.Trim(),
                Category = req.Category.Trim(),
                Publisher = req.Publisher?.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.LibraryTitles.Add(title);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/library/titles/{title.Id}", title);
        });

        api.MapPost("/library/copies", async (CreateLibraryCopyRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.Barcode) || !await db.LibraryTitles.AnyAsync(t => t.SchoolId == current.SchoolId && t.Id == req.TitleId))
                throw DomainException.Validation("Select a title and enter a barcode.");
            if (await db.LibraryCopies.AnyAsync(c => c.SchoolId == current.SchoolId && c.Barcode == req.Barcode.Trim().ToUpperInvariant()))
                throw DomainException.Conflict("Barcode already in use.");
            var copy = new LibraryCopy
            {
                SchoolId = current.SchoolId,
                TitleId = req.TitleId,
                Barcode = req.Barcode.Trim().ToUpperInvariant(),
                ShelfLocation = req.ShelfLocation?.Trim(),
                Status = CopyStatus.Available,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.LibraryCopies.Add(copy);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/library/copies/{copy.Id}", copy);
        });

        api.MapGet("/library/loans", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.LibraryLoans.AsNoTracking().Where(l => l.SchoolId == current.SchoolId).OrderByDescending(l => l.IssuedAtUtc).ToListAsync());
        });

        api.MapPost("/library/loans/issue", async (IssueLoanRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            if (req.StudentId.HasValue == req.EmployeeId.HasValue ||
                (req.StudentId is Guid sid && !await db.Students.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == sid && s.Status == StudentStatus.Active)) ||
                (req.EmployeeId is Guid eid && !await db.Employees.AnyAsync(e => e.SchoolId == current.SchoolId && e.Id == eid && e.IsActive)))
                throw DomainException.Validation("Select one active borrower.");
            var copy = await db.LibraryCopies.FirstOrDefaultAsync(c => c.Id == req.CopyId && c.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("LibraryCopy", req.CopyId);
            var loan = LibraryLoan.Issue(current.SchoolId, copy, current.UserId, req.StudentId, req.EmployeeId, req.DueDate);
            db.LibraryLoans.Add(loan);
            await db.SaveChangesAsync();
            await transaction.CommitAsync();
            return Results.Created($"/api/v1/library/loans/{loan.Id}", loan);
        });

        api.MapPost("/library/loans/{id:guid}/return", async (Guid id, ReturnLoanRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Librarian)) throw DomainException.Forbidden();
            var loan = await db.LibraryLoans.FirstOrDefaultAsync(l => l.Id == id && l.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("LibraryLoan", id);
            if (req.FinePerDay < 0 || req.Condition is not ("Good" or "Damaged" or "Lost"))
                throw DomainException.Validation("Choose a valid return condition and non-negative daily fine.");
            var copy = await db.LibraryCopies.FirstAsync(c => c.Id == loan.CopyId && c.SchoolId == current.SchoolId);
            var fine = loan.Return(copy, DateTimeOffset.UtcNow, req.FinePerDay, req.Condition);
            await db.SaveChangesAsync();
            return Results.Ok(new { loan.Id, fineAmount = fine, copyStatus = copy.Status.ToString(), loan.ReturnedAtUtc });
        });

        // TRN: Transport routes, vehicles, seat capacity enforced assignments
        api.MapGet("/transport/routes", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.TransportRoutes.AsNoTracking().Include(r => r.Stops).Where(r => r.SchoolId == current.SchoolId).ToListAsync()));

        api.MapPost("/transport/routes", async (CreateRouteRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk)) throw DomainException.Forbidden();
            var route = new TransportRoute
            {
                SchoolId = current.SchoolId,
                Code = req.Code.Trim().ToUpperInvariant(),
                Name = req.Name.Trim(),
                MonthlyFee = Money.NonNegative(req.MonthlyFee).Amount,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TransportRoutes.Add(route);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/transport/routes/{route.Id}", route);
        });

        api.MapGet("/transport/vehicles", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.TransportVehicles.AsNoTracking().Where(v => v.SchoolId == current.SchoolId).ToListAsync());
        });

        api.MapPost("/transport/vehicles", async (CreateVehicleRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk)) throw DomainException.Forbidden();
            if (req.SeatCapacity <= 0) throw DomainException.Validation("SeatCapacity must be positive.");
            if (string.IsNullOrWhiteSpace(req.RegistrationNumber) || (req.RouteId is Guid route &&
                !await db.TransportRoutes.AnyAsync(r => r.SchoolId == current.SchoolId && r.Id == route && r.IsActive)))
                throw DomainException.Validation("Enter a registration and select an active route.");
            var v = new TransportVehicle
            {
                SchoolId = current.SchoolId,
                RegistrationNumber = req.RegistrationNumber.Trim().ToUpperInvariant(),
                SeatCapacity = req.SeatCapacity,
                DriverName = req.DriverName?.Trim(),
                DriverPhone = req.DriverPhone?.Trim(),
                RouteId = req.RouteId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TransportVehicles.Add(v);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/transport/vehicles/{v.Id}", v);
        });

        api.MapPost("/transport/assignments", async (CreateTransportAssignmentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.TransportClerk)) throw DomainException.Forbidden();
            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            if (!await db.Students.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == req.StudentId && s.Status == StudentStatus.Active) ||
                !await db.TransportRoutes.AnyAsync(r => r.SchoolId == current.SchoolId && r.Id == req.RouteId && r.IsActive) ||
                (req.StopId is Guid stop && !await db.TransportStops.AnyAsync(t => t.SchoolId == current.SchoolId && t.RouteId == req.RouteId && t.Id == stop)))
                throw DomainException.Validation("Select an active student and a valid route.");
            if (await db.TransportAssignments.AnyAsync(a => a.SchoolId == current.SchoolId && a.StudentId == req.StudentId && a.IsActive))
                throw DomainException.Conflict("End the existing transport assignment first.");
            var vehicle = await db.TransportVehicles.AsNoTracking().FirstOrDefaultAsync(v => v.Id == req.VehicleId && v.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("TransportVehicle", req.VehicleId);
            if (!vehicle.IsActive || (vehicle.RouteId.HasValue && vehicle.RouteId != req.RouteId))
                throw DomainException.Validation("Vehicle does not serve this route.");
            var activeCount = await db.TransportAssignments.CountAsync(a => a.VehicleId == vehicle.Id && a.IsActive);
            if (activeCount >= vehicle.SeatCapacity)
                throw DomainException.Conflict($"Vehicle '{vehicle.RegistrationNumber}' is at full capacity ({vehicle.SeatCapacity} seats).");

            var assign = new TransportAssignment
            {
                SchoolId = current.SchoolId,
                StudentId = req.StudentId,
                VehicleId = req.VehicleId,
                RouteId = req.RouteId,
                StopId = req.StopId,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TransportAssignments.Add(assign);
            await db.SaveChangesAsync();
            await transaction.CommitAsync();
            return Results.Created($"/api/v1/transport/assignments/{assign.Id}", assign);
        });

        // INV: Inventory items, immutable stock ledger, purchase requests
        api.MapGet("/inventory/items", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.InventoryItems.AsNoTracking().Where(i => i.SchoolId == current.SchoolId).OrderBy(i => i.Sku).ToListAsync());
        });

        api.MapPost("/inventory/items", async (CreateInventoryItemRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            var item = new InventoryItem
            {
                SchoolId = current.SchoolId,
                Sku = req.Sku.Trim().ToUpperInvariant(),
                Name = req.Name.Trim(),
                Unit = req.Unit.Trim(),
                UnitCost = Money.NonNegative(req.UnitCost).Amount,
                ReorderLevel = Money.NonNegative(req.ReorderLevel).Amount,
                QuantityOnHand = 0m,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.InventoryItems.Add(item);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/inventory/items/{item.Id}", item);
        });

        api.MapPost("/inventory/movements", async (CreateStockMovementRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({req.ItemId.ToString()}))");
            var item = await db.InventoryItems.FirstOrDefaultAsync(i => i.Id == req.ItemId && i.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("InventoryItem", req.ItemId);
            var movement = item.ApplyMovement(req.MovementType, req.Quantity, current.UserId, req.Reason?.Trim());
            db.StockMovements.Add(movement);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.Created($"/api/v1/inventory/movements/{movement.Id}", new { movement.Id, itemId = item.Id, balanceAfter = movement.BalanceAfter });
        });

        api.MapPost("/inventory/purchase-requests", async (CreatePurchaseRequestDto req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.Reason)) throw DomainException.Validation("Enter a reason.");
            var item = await db.InventoryItems.AsNoTracking().FirstOrDefaultAsync(i => i.Id == req.ItemId && i.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("InventoryItem", req.ItemId);
            var qty = Money.Positive(req.RequestedQuantity).Amount;
            var pr = new PurchaseRequest
            {
                SchoolId = current.SchoolId,
                ItemId = item.Id,
                RequestedQuantity = qty,
                EstimatedTotalCost = decimal.Round(qty * item.UnitCost, 2, MidpointRounding.AwayFromZero),
                Reason = req.Reason.Trim(),
                Status = PurchaseRequestStatus.Pending,
                RequestedByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.PurchaseRequests.Add(pr);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/inventory/purchase-requests/{pr.Id}", pr);
        });

        api.MapPost("/inventory/purchase-requests/{id:guid}/approve", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var pr = await db.PurchaseRequests.FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("PurchaseRequest", id);
            authz.EnsureCanApproveFinance(pr.RequestedByUserId);
            if (current.UserId == pr.RequestedByUserId) throw DomainException.Forbidden();
            if (pr.Status != PurchaseRequestStatus.Pending) throw DomainException.Conflict("This request has already been decided.");
            pr.Status = PurchaseRequestStatus.Approved;
            pr.ApprovedByUserId = current.UserId;
            pr.DecidedAtUtc = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(pr);
        });

        api.MapPost("/inventory/purchase-requests/{id:guid}/receive", async (Guid id, decimal? quantity, string? invoice, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({id.ToString()}))");
            var request = await db.PurchaseRequests.SingleOrDefaultAsync(r => r.Id == id && r.SchoolId == current.SchoolId);
            if (request == null || request.Status != PurchaseRequestStatus.Approved)
                throw DomainException.Conflict("Select an approved purchase awaiting delivery.");
            var balance = request.RequestedQuantity - request.ReceivedQuantity;
            var delivery = quantity ?? balance;
            if (delivery <= 0 || delivery > balance || decimal.Round(delivery, 2) != delivery || invoice?.Length > 80)
                throw DomainException.Validation("Check delivered quantity and supplier invoice.");
            request.ReceivedQuantity += delivery;
            if (!string.IsNullOrWhiteSpace(invoice)) request.SupplierInvoice = invoice.Trim();
            if (request.ReceivedQuantity == request.RequestedQuantity) request.Status = PurchaseRequestStatus.Received;
            request.UpdatedBy = current.UserId;
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({request.ItemId.ToString()}))");
            var item = await db.InventoryItems.SingleAsync(i => i.Id == request.ItemId && i.SchoolId == current.SchoolId);
            var movement = item.ApplyMovement(StockMovementType.Receipt, delivery, current.UserId, $"Purchase {id} {invoice}");
            db.StockMovements.Add(movement);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.Ok(new { movement.Id, movement.BalanceAfter });
        });

        // HST: Hostel buildings, rooms, bed capacity allocations
        api.MapGet("/hostel/buildings", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.HostelBuildings.AsNoTracking().Include(b => b.Rooms).Where(b => b.SchoolId == current.SchoolId).ToListAsync());
        });

        api.MapPost("/hostel/buildings", async (CreateBuildingRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var b = new HostelBuilding { SchoolId = current.SchoolId, Name = req.Name.Trim(), GenderCategory = req.GenderCategory.Trim(), CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.HostelBuildings.Add(b);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/hostel/buildings/{b.Id}", b);
        });

        api.MapPost("/hostel/rooms", async (CreateHostelRoomRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.RoomNumber) || !await db.HostelBuildings.AnyAsync(b => b.SchoolId == current.SchoolId && b.Id == req.BuildingId))
                throw DomainException.Validation("Select a building and enter a room number.");
            if (req.BedCapacity <= 0) throw DomainException.Validation("BedCapacity must be positive.");
            var r = new HostelRoom
            {
                SchoolId = current.SchoolId,
                BuildingId = req.BuildingId,
                RoomNumber = req.RoomNumber.Trim(),
                BedCapacity = req.BedCapacity,
                MonthlyFee = Money.NonNegative(req.MonthlyFee).Amount,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.HostelRooms.Add(r);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/hostel/rooms/{r.Id}", r);
        });

        api.MapPost("/hostel/allocations", async (CreateHostelAllocationRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            if (!await db.Students.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == req.StudentId && s.Status == StudentStatus.Active))
                throw DomainException.Validation("Select an active student.");
            if (await db.HostelAllocations.AnyAsync(a => a.SchoolId == current.SchoolId && a.StudentId == req.StudentId && a.IsActive))
                throw DomainException.Conflict("Vacate the current bed first.");
            var room = await db.HostelRooms.AsNoTracking().FirstOrDefaultAsync(r => r.Id == req.RoomId && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("HostelRoom", req.RoomId);
            if (req.BedNumber < 1 || req.BedNumber > room.BedCapacity)
                throw DomainException.Validation("Bed number is out of range.");
            var activeInRoom = await db.HostelAllocations.Where(a => a.RoomId == room.Id && a.IsActive).ToListAsync();
            if (activeInRoom.Count >= room.BedCapacity)
                throw DomainException.Conflict($"Hostel room '{room.RoomNumber}' is at full bed capacity ({room.BedCapacity}).");
            if (activeInRoom.Any(a => a.BedNumber == req.BedNumber))
                throw DomainException.Conflict($"Bed #{req.BedNumber} in room '{room.RoomNumber}' is already occupied.");

            var alloc = new HostelAllocation
            {
                SchoolId = current.SchoolId,
                RoomId = room.Id,
                StudentId = req.StudentId,
                BedNumber = req.BedNumber,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.HostelAllocations.Add(alloc);
            await db.SaveChangesAsync();
            await transaction.CommitAsync();
            return Results.Created($"/api/v1/hostel/allocations/{alloc.Id}", alloc);
        });

        api.MapPost("/hostel/allocations/{id:guid}/vacate", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var alloc = await db.HostelAllocations.FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("HostelAllocation", id);
            alloc.IsActive = false;
            alloc.CheckOutDate = await db.SchoolDateAsync(current.SchoolId);
            await db.SaveChangesAsync();
            return Results.Ok(alloc);
        });

        // LMS: Homework & Assignments
        api.MapGet("/lms/assignments", async (Guid? sectionId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var q = db.Assignments.AsNoTracking().Where(a => a.SchoolId == current.SchoolId);
            if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childSectionIds = await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync();
                q = q.Where(a => childSectionIds.Contains(a.SectionId));
            }
            else if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                if (!current.IsInRole(RoleNames.Teacher)) throw DomainException.Forbidden();
                q = q.Where(a => db.TeacherAssignments.Any(t => t.SchoolId == current.SchoolId && t.IsActive &&
                    t.TeacherUserId == current.UserId && t.SectionId == a.SectionId && (t.SubjectId == a.SubjectId || t.IsClassTeacher)));
            }
            if (sectionId is not null) q = q.Where(a => a.SectionId == sectionId);
            return Results.Ok(await q.OrderByDescending(a => a.DueDate).ToListAsync());
        });

        api.MapPost("/lms/assignments", async (CreateAssignmentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanEnterMarksAsync(req.SectionId, req.SubjectId);
            if (string.IsNullOrWhiteSpace(req.Title) ||
                !await db.Sections.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == req.SectionId) ||
                !await db.Subjects.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == req.SubjectId && s.IsActive))
                throw DomainException.Validation("Select an active subject, section and title.");
            if (req.AttachmentId is Guid attachment && !await db.Attachments.AnyAsync(a =>
                a.SchoolId == current.SchoolId && a.Id == attachment && a.CreatedBy == current.UserId &&
                a.OwnerResourceType == "Homework" && a.ContentType == "application/pdf"))
                throw DomainException.Validation("Choose your own PDF attachment.");
            var a = new Assignment
            {
                AttachmentId = req.AttachmentId,
                SchoolId = current.SchoolId,
                SectionId = req.SectionId,
                SubjectId = req.SubjectId,
                CreatedByTeacherId = current.UserId,
                Title = req.Title.Trim(),
                Description = req.Description.Trim(),
                DueDate = req.DueDate,
                MaxScore = Money.Positive(req.MaxScore, "MaxScore").Amount,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Assignments.Add(a);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/lms/assignments/{a.Id}", a);
        });

        api.MapGet("/lms/assignments/{id:guid}/submissions", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var assignment = await db.Assignments.AsNoTracking().FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assignment", id);

            var subsQ = db.AssignmentSubmissions.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && s.AssignmentId == assignment.Id);

            if (current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                if (current.IsInRole(RoleNames.Auditor)) await authz.EnsureCanAccessSectionAsync(assignment.SectionId, requireWrite: false);
                else await authz.EnsureCanEnterMarksAsync(assignment.SectionId, assignment.SubjectId);
            }
            else
            {
                if (!current.IsInAnyRole(RoleNames.Student, RoleNames.Guardian)) throw DomainException.Forbidden();
                var authorizedStudentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                subsQ = subsQ.Where(s => authorizedStudentIds.Contains(s.StudentId));
            }

            var subs = await subsQ
                .Join(
                    db.Students.AsNoTracking().Where(st => st.SchoolId == current.SchoolId),
                    sub => sub.StudentId,
                    st => st.Id,
                    (sub, st) => new
                    {
                        sub.Id,
                        sub.AssignmentId,
                        sub.StudentId,
                        studentName = st.FullName,
                        admissionNumber = st.AdmissionNumber,
                        sub.AttachmentId,
                        sub.ResponseText,
                        sub.Status,
                        sub.Score,
                        sub.Feedback,
                        submittedAtUtc = sub.CreatedAtUtc,
                        sub.GradedAtUtc
                    })
                .OrderByDescending(x => x.submittedAtUtc)
                .ToListAsync();

            return Results.Ok(subs);
        });

        api.MapPost("/lms/assignments/{id:guid}/submissions", async (Guid id, SubmitAssignmentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            await authz.EnsureCanAccessStudentAsync(req.StudentId, requireFinance: false);
            var assignment = await db.Assignments.AsNoTracking().FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assignment", id);
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Guardian, RoleNames.Student, RoleNames.Teacher)
                || !await db.Enrolments.AnyAsync(e => e.SchoolId == current.SchoolId && e.StudentId == req.StudentId &&
                    e.SectionId == assignment.SectionId && e.IsActive)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.ResponseText)) throw DomainException.Validation("Enter a response.");
            if (req.AttachmentId is Guid attachment && !await db.Attachments.AnyAsync(a =>
                a.SchoolId == current.SchoolId && a.Id == attachment && a.CreatedBy == current.UserId &&
                a.OwnerResourceType == "HomeworkResponse" && a.ContentType == "application/pdf"))
                throw DomainException.Validation("Choose your own PDF attachment.");
            var sub = new AssignmentSubmission
            {
                AttachmentId = req.AttachmentId,
                SchoolId = current.SchoolId,
                AssignmentId = assignment.Id,
                StudentId = req.StudentId,
                ResponseText = req.ResponseText.Trim(),
                Status = "Submitted",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.AssignmentSubmissions.Add(sub);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/lms/submissions/{sub.Id}", sub);
        });

        api.MapPost("/lms/submissions/{id:guid}/grade", async (Guid id, GradeSubmissionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            var sub = await db.AssignmentSubmissions.FirstOrDefaultAsync(s => s.Id == id && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("AssignmentSubmission", id);
            var assignment = await db.Assignments.AsNoTracking().FirstAsync(a => a.Id == sub.AssignmentId);
            await authz.EnsureCanEnterMarksAsync(assignment.SectionId, assignment.SubjectId);
            sub.Grade(req.Score, assignment.MaxScore, req.Feedback, current.UserId);
            await db.SaveChangesAsync();
            return Results.Ok(sub);
        });
    }
}
